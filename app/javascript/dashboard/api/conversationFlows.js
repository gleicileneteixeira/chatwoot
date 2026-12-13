/* global axios */
import ApiClient from './ApiClient';

class ConversationFlowsAPI extends ApiClient {
  constructor() {
    super('conversation_flows', { accountScoped: true });
  }

  runs(id) {
    return axios.get(`${this.url}/${id}/runs`);
  }
}

export default new ConversationFlowsAPI();
