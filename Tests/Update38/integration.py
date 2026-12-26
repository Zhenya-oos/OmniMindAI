from pathlib import Path
r=Path('OmniMindAI')
checks=[]
def check(result, name):
    assert result,name
    checks.append(name)
vm=(r/'ViewModels/AppViewModel.swift').read_text()
media=(r/'Views/MediaStudioView.swift').read_text()
settings=(r/'Views/SettingsView.swift').read_text()
chat=(r/'Views/ChatView.swift').read_text()
check('createVideoInStudio()' not in media, 'studio no generation call')
check('selectedVideoModel' not in media and 'selectedVideoModel' not in settings, 'no video picker')
check('guard MediaGenerationPolicy.videoEnabled' in (r/'Services/AnyModelService.swift').read_text(), 'AnyModel hard guard')
check('guard MediaGenerationPolicy.videoEnabled' in (r/'Services/GeminiService.swift').read_text(), 'Gemini hard guard')
check('.filter(ModelCatalogPolicy.isChat)' in vm, 'cached chat filter')
check('ModelCatalogPolicy.routerChat(item)' in (r/'Services/KeychainService.swift').read_text(), 'router capability filter')
check('cloudVendor = vendor' in chat and 'cloudVendor = nil' in chat, 'vendor navigation')
check('@ViewBuilder\n    private var councilSection' in settings, 'RC2 compilation fix preserved')
check('pending: pendingImagePrompt' in vm, 'contextual image routing wired')
check('ModelCatalogPolicy.contextText(message.content)' in vm, 'history filter wired')
check('CURRENT_PROJECT_VERSION: "15"' in Path('project.yml').read_text(), 'build number')
print(f'Update 3.8: {len(checks)} static integration checks passed')
