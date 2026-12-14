import AppKit
import SwiftUI

public struct HydraTypeTabView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var hydraType: HydraTypeService
    public let tokens: HydraThemeTokens

    @State private var spokenInput: String = ""
    @State private var replacementInput: String = ""

    public init(appState: AppState, hydraType: HydraTypeService, tokens: HydraThemeTokens) {
        self.appState = appState
        self.hydraType = hydraType
        self.tokens = tokens
    }

    public var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Toggle("HydraType", isOn: $appState.settings.dictationEnabled)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(tokens.textPrimary)

                    Picker("", selection: $appState.settings.dictationLanguage) {
                        ForEach(DictationLanguage.allCases) { lang in
                            Text(lang.label).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 115)

                    Picker("", selection: $appState.settings.dictationStyle) {
                        ForEach(DictationStyle.allCases) { style in
                            Text(style.label).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .frame(width: 105)
                }

                HStack(spacing: 8) {
                    Button {
                        hydraType.toggleDictation(settings: appState.settings)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: hydraType.status == .listening ? "stop.fill" : "mic.fill")
                            Text(hydraType.status == .listening ? "Selesai" : "Dikte (\(appState.settings.dictationHotkey.displayText))")
                        }
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(hydraType.status == .listening ? HydraColors.amberAlert : tokens.accentFill)
                        .foregroundColor(hydraType.status == .listening ? HydraColors.notchObsidian : tokens.accentForeground)
                        .cornerRadius(7)
                    }
                    .buttonStyle(.plain)
                    .disabled(!appState.settings.dictationEnabled)

                    Toggle("Buang filler", isOn: $appState.settings.removeFillers)
                        .controlSize(.mini)
                        .font(.system(size: 10))
                        .foregroundColor(tokens.textSecondary)

                    Toggle("Tempel", isOn: $appState.settings.autoPasteAfterDictation)
                        .controlSize(.mini)
                        .font(.system(size: 10))
                        .foregroundColor(tokens.textSecondary)
                }

                ScrollView {
                    let preview = hydraType.status == .listening ? hydraType.liveTranscript : hydraType.lastFormattedResult
                    Text(preview.isEmpty ? (hydraType.statusNote.isEmpty ? "Teks dikte tampil di sini." : hydraType.statusNote) : preview)
                        .font(.system(size: 10.5))
                        .foregroundColor(preview.isEmpty ? tokens.textSecondary : tokens.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                }
                .background(tokens.surface)
                .cornerRadius(7)
            }
            .frame(maxWidth: .infinity)

            Divider().background(tokens.border)

            VStack(alignment: .leading, spacing: 5) {
                Text("Kosakata")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(tokens.textPrimary)
                HStack(spacing: 4) {
                    TextField("Ucap", text: $spokenInput)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                    TextField("Teks", text: $replacementInput)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                    Button("+") {
                        let s = spokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        let r = replacementInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !s.isEmpty, !r.isEmpty else { return }
                        appState.settings.customVocabulary.append(CustomVocabEntry(spoken: s, replacement: r))
                        spokenInput = ""
                        replacementInput = ""
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(appState.settings.customVocabulary) { item in
                            HStack {
                                Text("\(item.spoken) -> \(item.replacement)")
                                    .font(.system(size: 10))
                                    .foregroundColor(tokens.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    appState.settings.customVocabulary.removeAll { $0.id == item.id }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9))
                                        .foregroundColor(tokens.textSecondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(5)
                            .background(tokens.surface)
                            .cornerRadius(6)
                        }
                    }
                }
            }
            .frame(width: 175)
        }
    }
}
