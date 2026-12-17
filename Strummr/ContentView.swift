//
//  ContentView.swift
//  Strummr
//
//  Created by Albert Gonzales on 12/10/26.
//

import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Screens you can navigate to from the home screen.
enum Route: Hashable {
    case chart(ChartRoute)
    case library
    case mySongs
    case editor(UUID)
    case tuner
}

/// Wraps an analyzed chart so it can be pushed onto the navigation stack.
struct ChartRoute: Hashable {
    let id = UUID()
    let chart: ChordChart

    static func == (lhs: ChartRoute, rhs: ChartRoute) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct ContentView: View {
    @State private var path: [Route] = []
    @State private var store = SongStore()
    @State private var patterns = PatternStore()
    /// One guitar for the whole app, so screens never fight over the speaker.
    @State private var audio = GuitarAudioEngine()
    @State private var showSplash = true
    @State private var homeRevealed = false
    @State private var homeLogoFrame: CGRect = .zero
    @State private var showingImporter = false
    @State private var showingImportChoices = false
    @State private var importKind: ImportKind = .sheetMusic
    @State private var showingPhotos = false
    @State private var photoItem: PhotosPickerItem?
    @State private var analysisTask: Task<Void, Never>?
    @State private var analyzingName: String?
    @State private var errorMessage: String?

    enum ImportKind {
        case sheetMusic, recording, chordSheet
    }

    var body: some View {
        ZStack {
            mainContent

            if let analyzingName {
                ListeningOverlay(name: analyzingName) {
                    analysisTask?.cancel()
                }
                .transition(.opacity)
                .zIndex(1)
            }

            if showSplash {
                SplashView(homeLogoFrame: homeLogoFrame, onFinished: finishSplash)
                    .zIndex(1)
            }
        }
        .tint(Theme.accent)
        .preferredColorScheme(.light)
        #if os(macOS)
        .frame(minWidth: 720, minHeight: 600)
        #endif
    }

    /// The splash logo has landed on the home logo: swap them (they look identical) and bring in the buttons.
    private func finishSplash() {
        showSplash = false
        homeRevealed = true
    }

    private var mainContent: some View {
        NavigationStack(path: $path) {
            HomeView(revealed: homeRevealed,
                     logoVisible: !showSplash,
                     onLogoFrame: { homeLogoFrame = $0 },
                     onImport: { showingImportChoices = true },
                     onTryDemo: loadDemo,
                     onWriteSong: { path.append(.mySongs) },
                     onLibrary: { path.append(.library) },
                     onTuner: { path.append(.tuner) })
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .chart(let chartRoute):
                        SongChartView(chart: chartRoute.chart)
                    case .library:
                        ChordLibraryView()
                    case .tuner:
                        TunerView()
                    case .mySongs:
                        SongListView(onOpen: { id in path.append(.editor(id)) })
                    case .editor(let id):
                        if let song = store.song(id: id) {
                            SongBuilderView(song: song)
                        } else {
                            ContentUnavailableView("Song not found", systemImage: "questionmark.folder")
                        }
                    }
                }
        }
        .environment(store)
        .environment(patterns)
        .environment(audio)
        // Render the guitar's notes in the background at launch, so the home screen,
        // chords and tuner sound instantly.
        .task { audio.warmUp(midiNotes: 40...76) }
        .confirmationDialog("Import a song", isPresented: $showingImportChoices, titleVisibility: .visible) {
            Button("Sheet music (MusicXML)") {
                importKind = .sheetMusic
                showingImporter = true
            }
            Button("Chord sheet (text file)") {
                importKind = .chordSheet
                showingImporter = true
            }
            Button("Audio or video file") {
                importKind = .recording
                showingImporter = true
            }
            Button("Video from Photos") {
                showingPhotos = true
            }
        } message: {
            Text("Strummr can read the chords in sheet music or a chord sheet, or listen to a recording you have and work out its chords.")
        }
        .fileImporter(isPresented: $showingImporter,
                      allowedContentTypes: allowedImportTypes) { result in
            handleImport(result)
        }
        .photosPicker(isPresented: $showingPhotos, selection: $photoItem, matching: .videos)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            analyzePhotoVideo(item)
        }
        .alert("Couldn’t open that file", isPresented: showingError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    /// .musicxml and .xml files. `.data` is included because apps like MuseScore
    /// register their own file type for .musicxml, which would otherwise be greyed out.
    static let importTypes: [UTType] = {
        let candidates: [UTType?] = [
            UTType(filenameExtension: "musicxml", conformingTo: .xml),
            UTType(filenameExtension: "mxl"),
            UTType.xml,
            UTType.data,
        ]
        return candidates.compactMap { $0 }
    }()

    /// Any audio or video file (mp3, m4a, wav, aiff, mp4, mov…).
    static let recordingTypes: [UTType] = [.audiovisualContent, .audio, .movie]

    /// Chord sheets: plain text (.txt) and ChordPro files.
    static let chordSheetTypes: [UTType] = [.plainText, .text]
        + ["cho", "chopro", "chordpro", "crd"].compactMap { UTType(filenameExtension: $0) }

    private var allowedImportTypes: [UTType] {
        switch importKind {
        case .sheetMusic: Self.importTypes
        case .recording: Self.recordingTypes
        case .chordSheet: Self.chordSheetTypes
        }
    }

    private var showingError: Binding<Bool> {
        Binding(get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } })
    }

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            if RecordingImporter.canOpen(url) {
                analyzeRecording(at: url)
                return
            }
            let textExtensions = ["txt", "text", "cho", "chopro", "chordpro", "crd"]
            if importKind == .chordSheet || textExtensions.contains(url.pathExtension.lowercased()) {
                importChordSheet(at: url)
                return
            }
            let hasAccess = url.startAccessingSecurityScopedResource()
            defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
            do {
                show(try MusicXMLParser.parse(url: url))
            } catch {
                errorMessage = error.localizedDescription
            }
        case .failure(let error):
            errorMessage = error.localizedDescription
        }
    }

    /// Turns a chord sheet (text file) into a new song in My Songs and opens it.
    private func importChordSheet(at url: URL) {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        guard let text = (try? String(contentsOf: url, encoding: .utf8))
                ?? (try? String(contentsOf: url, encoding: .isoLatin1)) else {
            errorMessage = "Strummr couldn’t read that file as text."
            return
        }
        var sheet = ChordProText.sheet(from: text)
        // Save the strumming patterns the sheet spells out, then point the chords at them.
        sheet.renamePatterns(patterns.adopt(sheet.patterns))
        guard sheet.lines.contains(where: { !$0.chords.isEmpty }) else {
            errorMessage = "Strummr didn’t find any chords in that file. Put chords on the line above the lyrics, or in brackets like [G]word."
            return
        }
        var song = UserSong()
        song.title = sheet.title ?? url.deletingPathExtension().lastPathComponent
        if let tempo = sheet.tempo { song.tempo = tempo }
        if let capo = sheet.capo { song.capo = capo }
        song.lines = sheet.lines
        store.add(song)
        path.append(.editor(song.id))
    }

    /// Listens to an audio or video file the user picked and opens its chord chart.
    private func analyzeRecording(at url: URL) {
        let name = url.deletingPathExtension().lastPathComponent
        runAnalysis(named: name) {
            let hasAccess = url.startAccessingSecurityScopedResource()
            defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
            return try await RecordingImporter.chart(from: url)
        }
    }

    /// Same, for a video picked from the photo library.
    private func analyzePhotoVideo(_ item: PhotosPickerItem) {
        runAnalysis(named: "your video") {
            guard let movie = try await item.loadTransferable(type: PickedMovie.self) else {
                throw MediaAudioLoader.LoadError.noAudioTrack
            }
            defer { try? FileManager.default.removeItem(at: movie.url) }
            return try await RecordingImporter.chart(from: movie.url, title: "Video from Photos")
        }
    }

    private func runAnalysis(named name: String, _ work: @escaping @MainActor () async throws -> ChordChart) {
        analysisTask?.cancel()
        withAnimation { analyzingName = name }
        analysisTask = Task {
            do {
                let chart = try await work()
                if !Task.isCancelled { path.append(.chart(ChartRoute(chart: chart))) }
            } catch is CancellationError {
                // The user cancelled.
            } catch {
                errorMessage = error.localizedDescription
            }
            withAnimation { analyzingName = nil }
            analysisTask = nil
        }
    }

    private func loadDemo() {
        do {
            show(try SampleSong.load())
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func show(_ song: Song) {
        let chart = ChordAnalyzer().analyze(song)
        path.append(.chart(ChartRoute(chart: chart)))
    }
}

/// Shown while a recording is being analyzed.
struct ListeningOverlay: View {
    let name: String
    let onCancel: () -> Void

    var body: some View {
        ZStack {
            Theme.ink.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView()
                    .controlSize(.large)
                Text("Listening to “\(name)”…")
                    .font(.system(.headline, design: .rounded))
                    .multilineTextAlignment(.center)
                Text("Finding the beat and the chords")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Cancel", role: .cancel, action: onCancel)
                    .buttonStyle(.bordered)
            }
            .padding(24)
            .frame(maxWidth: 320)
            .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
            .shadow(color: Theme.ink.opacity(0.2), radius: 20, y: 8)
            .padding()
        }
    }
}

/// A video from the photo library, copied to a temporary file.
nonisolated struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(ext)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

#Preview {
    ContentView()
}
