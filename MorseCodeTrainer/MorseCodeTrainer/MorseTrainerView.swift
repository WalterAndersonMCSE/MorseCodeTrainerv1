import SwiftUI

enum NewsSource: String, CaseIterable, Identifiable {
    case arrl
    case rtty
    case qst

    var id: String { rawValue }
}

struct MorseTrainerView: View {
    @StateObject var viewModel = MorseTrainerViewModel()
    @State private var wpm: Int = 5
    @State private var selectedSource: NewsSource = .arrl
    
    @AppStorage("morse.wpm") private var storedWPM: Int = 5
    @AppStorage("morse.source") private var storedSourceRaw: String = NewsSource.arrl.rawValue

    var body: some View {
        NavigationStack {
            VStack {
                Text("Morse Code Trainer")
                    .font(.title2)
                    .bold()
                
                Text(viewModel.status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                
                Text("Source: \(selectedSource.rawValue.capitalized)")
                    .font(.subheadline)
                Text("WPM: \(wpm)")
                    .font(.subheadline)
                
                Picker("Source", selection: $selectedSource) {
                    ForEach(NewsSource.allCases) { source in
                        Text(source.rawValue.capitalized)
                    }
                }
                .pickerStyle(SegmentedPickerStyle())
                .padding()

                Stepper(value: $wpm, in: 1...40) {
                    Text("WPM: \(wpm)")
                }
                .padding()
                
                if viewModel.isPlaying {
                    Button(role: .destructive) {
                        viewModel.stop()
                    } label: {
                        Text("Stop")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button {
                        Task { await viewModel.start(wpm: wpm, source: selectedSource) }
                    } label: {
                        Text("Start")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                
                VStack(alignment: .leading, spacing: 8) {
                    Text("Tone Frequency")
                        .font(.subheadline)
                        .bold()
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(viewModel.toneFrequencies, id: \.self) { freq in
                                Button(action: { viewModel.selectedFrequency = freq }) {
                                    Text("\(freq) Hz")
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(viewModel.selectedFrequency == freq ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.1))
                                        .foregroundStyle(viewModel.selectedFrequency == freq ? .primary : .secondary)
                                        .clipShape(Capsule())
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Message: \(viewModel.sourceText.isEmpty ? "—" : viewModel.sourceText)")
                    Text("Feedback: \(viewModel.feedback.isEmpty ? "—" : viewModel.feedback)")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            }
            .navigationTitle("Morse Trainer")
            .onAppear {
                wpm = storedWPM
                selectedSource = NewsSource(rawValue: storedSourceRaw) ?? .arrl
            }
            .onChange(of: wpm) { new in
                storedWPM = new
            }
            .onChange(of: selectedSource) { new in
                storedSourceRaw = new.rawValue
            }
        }
    }
}
