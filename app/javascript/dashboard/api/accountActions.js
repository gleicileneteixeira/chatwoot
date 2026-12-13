/* global axios */

import ApiClient from './ApiClient';

class AccountActions extends ApiClient {
  constructor() {
    super('actions', { accountScoped: true });
  }

  // O contato principal (base) fica; o duplicado (mergee) é absorvido.
  merge(baseId, mergeeId) {
    return axios.post(`${this.url}/contact_merge`, {
      base_contact_id: baseId,
      mergee_contact_id: mergeeId,
    });
  }

  // Contagens do que vai junto, para a tela de confirmação da mesclagem.
  previewMerge(baseId, mergeeId) {
    return axios.get(`${this.url}/contact_merge/preview`, {
      params: {
        base_contact_id: baseId,
        mergee_contact_id: mergeeId,
      },
    });
  }
}

export default new AccountActions();
