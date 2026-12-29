from pathlib import Path
r=Path('OmniMindAI')
vm=(r/'ViewModels/AppViewModel.swift').read_text()
anyservice=(r/'Services/AnyModelService.swift').read_text()
settings=(r/'Views/SettingsView.swift').read_text()
media=(r/'Views/MediaStudioView.swift').read_text()
chat=(r/'Views/ChatView.swift').read_text()
assert 'Для фото выберите визуальный маршрут' not in anyservice
assert 'currentHasImage ||' in anyservice
assert 'visionCandidates' not in (r/'Services/AnyModelCatalog.swift').read_text()
assert '"перенеси", "перенести"' in (r/'Services/DocumentExportService.swift').read_text()
assert vm.index('AnswerExport.format(for: text, explicit: requestedDocFormat') < vm.index('let historyForContext =')
assert 'exportAsync(markdown: source.content, format: format)' in vm
assert 'reference: editReference' in vm and '"images/edits"' in anyservice
assert 'MediaGenerationPolicy.editBody' in anyservice
assert 'modelProvider(model)' in settings and 'modelProvider(model)' in chat
assert 'includeGoogleInCouncil: true' in vm and 'GeminiService.shared.generateChatResponse(messages: messages' in vm
assert 'MediaGenerationPolicy.qualities(model: model)' in media
assert 'restoreParsedSpaces(attributed, source: processedLines)' in chat
assert 'isPrimaryCandidate' in (r/'Services/TavilyService.swift').read_text()
assert 'videoEnabled = false' in (r/'Services/MediaGenerationPolicy.swift').read_text()
for file in ['project.yml','.github/workflows/build-ipa.yml','codemagic.yaml']:
    assert 'CURRENT_PROJECT_VERSION: "20"' in Path(file).read_text()
assert '<key>CFBundleVersion</key>\n\t<string>20</string>' in (r/'Resources/Info.plist').read_text()
print('RC4 integration: 16 static checks passed')
