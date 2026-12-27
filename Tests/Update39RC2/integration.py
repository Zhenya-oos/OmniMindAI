from pathlib import Path
r=Path('OmniMindAI')
vm=(r/'ViewModels/AppViewModel.swift').read_text()
view=(r/'Views/ChatView.swift').read_text()
settings=(r/'Views/SettingsView.swift').read_text()
assert 'chatCatalogCache.resolve' in vm
assert 'var chatTextModels: [String] { catalogSnapshot.chat }' in vm
assert 'var councilTextModels: [String] { catalogSnapshot.council }' in vm
assert 'councilTextModels.contains(' not in vm
assert 'chatTextModels.contains(' not in vm
for name in ['availableTextModels','availableOpenRouterModels','activeAnyModels','allowPaidRouterChat']:
    assert f'oldValue != {name} {{ invalidateChatCatalog() }}' in vm, name
for name in ['anyModelApiKey','geminiApiKey','openRouterApiKey']:
    assert f'Self.hasCatalogKey(oldValue) != Self.hasCatalogKey({name}) {{ invalidateChatCatalog() }}' in vm, name
assert 'cachedCloudGroups.removeAll' in vm and 'cachedCouncilGroups = nil' in vm
assert 'appState.cloudModelGroups(tier: cloudTier)' in view
assert 'SettingsCatalogPicker' in settings and '.sheet(item: $catalogPickerField)' in settings
assert 'nonisolated func fetchAvailableModels()' in (r/'Services/KeychainService.swift').read_text()
assert 'appendMessage(userMsg, to: targetSessionID)\n        await Task.yield()' in vm
assert 'MediaGenerationPolicy.videoEnabled' in (r/'Services/AnyModelService.swift').read_text()
print('RC2 integration: cache dependencies, lazy pickers, off-main decoding, send ordering verified')
