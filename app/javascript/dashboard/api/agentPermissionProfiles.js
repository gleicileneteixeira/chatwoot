import ApiClient from './ApiClient';

class AgentPermissionProfiles extends ApiClient {
  constructor() {
    super('agent_permission_profiles', { accountScoped: true });
  }
}

export default new AgentPermissionProfiles();
