/* global axios */
import ApiClient from './ApiClient';

class AccountBackupAPI extends ApiClient {
  constructor() {
    super('account_backup', { accountScoped: true });
  }

  updateConfig(payload) {
    return axios.put(this.url, payload);
  }

  generate() {
    return axios.post(`${this.url}/generate`);
  }

  exportConversations(filters) {
    return axios.post(`${this.url}/export_conversations`, filters);
  }

  previewRestore(formData) {
    return axios.post(`${this.url}/preview_restore`, formData);
  }

  restore(formData) {
    return axios.post(`${this.url}/restore`, formData);
  }
}

export default new AccountBackupAPI();
