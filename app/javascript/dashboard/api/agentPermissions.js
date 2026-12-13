import ApiClient from './ApiClient';

class AgentPermissions extends ApiClient {
  constructor() {
    super('agent_permissions', { accountScoped: true });
  }
}

export default new AgentPermissions();
