import PhotosUI
import SwiftUI
import TrustKit
import VisionKit

/// One sheet for anything on your mind: type, talk, photograph or scan. A brain dump takes one line per item.
struct QuickCaptureSheet: View {
    @ObservedObject var store: CaptureStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var dictation = Dictation()
    @FocusState private var focused: Bool
    @State private var dump = false
    @State private var images: [UIImage] = []
    @State private var pickerItem: PhotosPickerItem?
    @State private var scanning = false
    @State private var readingText = false

    private var text: Binding<String> { $dictation.text }
    private var preview: CaptureParser.Result? {
        dump || dictation.text.isEmpty ? nil : CaptureParser.parse(dictation.text)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.m) {
                Picker("Mode", selection: $dump) {
                    Text("Capture").tag(false)
                    Text("Brain dump").tag(true)
                }
                .pickerStyle(.segmented)

                TextField(dump ? "One thing per line. Sort it later." : "Dentist next Tue 3pm, fix sink Saturday 2 hours…",
                          text: text, axis: .vertical)
                    .lineLimit(dump ? 6...14 : 2...6)
                    .focused($focused)
                    .font(TypeScale.body).foregroundColor(Palette.text)
                    .padding(Space.m)
                    .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(Palette.panel))

                if let p = preview, p.due != nil || p.durationMinutes != nil {
                    Label(previewText(p), systemImage: Icon.agenda)
                        .font(TypeScale.caption).foregroundColor(Palette.textDim)
                }
                if let problem = dictation.problem {
                    Text(problem).font(TypeScale.caption).foregroundColor(Palette.gold).fixedSize(horizontal: false, vertical: true)
                }
                if readingText { Label("Reading text from the image…", systemImage: "text.viewfinder").font(TypeScale.caption).foregroundColor(Palette.faint) }

                if !images.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(images.indices, id: \.self) { i in
                                Image(uiImage: images[i]).resizable().scaledToFill()
                                    .frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: Radius.chip))
                            }
                        }
                    }
                    .edgeFade()
                }

                HStack(spacing: Space.s) {
                    Button { dictation.toggle() } label: {
                        Label(dictation.listening ? "Stop" : "Talk", systemImage: dictation.listening ? "stop.circle.fill" : "mic")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    PhotosPicker(selection: $pickerItem, matching: .images) { Label("Photo", systemImage: "photo") }
                        .buttonStyle(SecondaryButtonStyle())
                    if VNDocumentCameraViewController.isSupported {
                        Button { scanning = true } label: { Label("Scan", systemImage: "doc.viewfinder") }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                }
                .labelStyle(.iconOnly)
                .font(.system(.body))

                Spacer()
                Button(dump ? "Add \(CaptureParser.splitDump(dictation.text).count) items" : "Save", action: save)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(dictation.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && images.isEmpty)
            }
            .padding(Space.l)
            .background(Palette.shell.ignoresSafeArea())
            .navigationTitle(dump ? "Brain dump" : "Quick capture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dictation.stop(); dismiss() } } }
            .onAppear { focused = true }
            .onChange(of: pickerItem) { item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                        await addImages([img], source: "photo")
                    }
                    pickerItem = nil
                }
            }
            .fullScreenCover(isPresented: $scanning) {
                DocumentScanner { pages in
                    scanning = false
                    Task { await addImages(pages, source: "scan") }
                }
                .ignoresSafeArea()
            }
        }
        .tint(Palette.accent)
        .presentationDetents([.medium, .large])
    }

    @State private var imageSource = "photo"

    private func addImages(_ new: [UIImage], source: String) async {
        guard !new.isEmpty else { return }
        images += new
        imageSource = source
        readingText = true
        let text = await OCR.text(in: new)
        readingText = false
        // Keep what you typed; the recognized text goes in the item's details, not the title.
        if dictation.text.isEmpty, let first = text.components(separatedBy: .newlines).first(where: { !$0.isEmpty }) {
            dictation.text = String(first.prefix(80))
        }
        ocrText = [ocrText, text].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    @State private var ocrText: String?

    private func save() {
        dictation.stop()
        if dump {
            _ = store.addDump(dictation.text, source: dictation.used ? "voice" : "typed")
        } else {
            let names = images.compactMap { store.saveImage($0) }
            store.add(dictation.text, source: images.isEmpty ? (dictation.used ? "voice" : "typed") : imageSource,
                      attachments: names, detail: ocrText)
        }
        Haptics.success()
        dismiss()
    }

    private func previewText(_ p: CaptureParser.Result) -> String {
        var parts: [String] = []
        if let d = p.due { parts.append(p.hasTime ? d.formatted(date: .abbreviated, time: .shortened) : d.formatted(date: .abbreviated, time: .omitted)) }
        if let m = p.durationMinutes { parts.append(Fmt.duration(m * 60)) }
        return "\(p.title) · " + parts.joined(separator: " · ")
    }
}
