/* global axios */
import ApiClient from './ApiClient';

class ConversationFlowsAPI extends ApiClient {
  constructor() {
    super('conversation_flows', { accountScoped: true });
  }

  runs(id) {
    return axios.get(`${this.url}/${id}/runs`);
  }

  // Fluxos ativos para chamar na mão na conversa (igual macro).
  available(conversationId) {
    return axios.get(`${this.url}/available`, {
      params: { conversation_id: conversationId },
    });
  }

  execute(id, conversationId) {
    return axios.post(`${this.url}/${id}/execute`, {
      conversation_id: conversationId,
    });
  }
}

export default new ConversationFlowsAPI();
