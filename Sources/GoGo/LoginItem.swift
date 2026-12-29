import ServiceManagement

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Liga ou desliga. Retorna o que o usuário precisa saber quando não deu certo.
    static func setEnabled(_ enabled: Bool) -> String? {
        let service = SMAppService.mainApp
        do {
            if enabled { try service.register() } else { try service.unregister() }
        } catch {
            // Desativado nos Ajustes: o registro falha, mas o caminho é autorizar lá.
            guard enabled, service.status == .requiresApproval else {
                return "Não foi possível alterar: \(error.localizedDescription)"
            }
        }
        guard enabled, service.status == .requiresApproval else { return nil }
        SMAppService.openSystemSettingsLoginItems()
        return "Autorize o GoGo em Ajustes do Sistema → Geral → Itens de Início."
    }
}
