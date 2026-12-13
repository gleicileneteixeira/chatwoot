/* global axios */

import ApiClient from './ApiClient';

class NotificationSubscriptions extends ApiClient {
  constructor() {
    super('notification_subscriptions');
  }

  // Pede ao servidor um push de verdade para a inscrição deste navegador,
  // para provar a entrega de ponta a ponta (botão testar do perfil).
  testPush({ endpoint, title, body }) {
    return axios.post(`${this.url}/test`, { endpoint, title, body });
  }

  destroy(pushToken) {
    return axios.delete(this.url, { params: { push_token: pushToken } });
  }
}

export default new NotificationSubscriptions();
