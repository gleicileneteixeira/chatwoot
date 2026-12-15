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

  // Exportar o fluxo salvo como JSON (arquivo para guardar/compartilhar).
  exportFlow(id) {
    return axios.get(`${this.url}/${id}/export`);
  }

  // Importar um JSON exportado: entra como fluxo novo (inativo).
  importFlow(flow) {
    return axios.post(`${this.url}/import`, { flow });
  }

  // Testar o fluxo da tela sem enviar nada de verdade.
  simulate(payload) {
    return axios.post(`${this.url}/simulate`, payload);
  }
}

export default new ConversationFlowsAPI();
