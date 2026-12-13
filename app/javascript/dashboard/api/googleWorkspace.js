/* global axios */
import ApiClient from './ApiClient';

class GoogleWorkspaceAPI extends ApiClient {
  constructor() {
    super('google_workspace', { accountScoped: true });
  }

  authorize() {
    return axios.post(`${this.url}/authorize`);
  }

  update(payload) {
    return axios.patch(this.url, payload);
  }

  syncNow() {
    return axios.post(`${this.url}/sync_now`);
  }

  disconnect() {
    return axios.delete(this.url);
  }
}

export default new GoogleWorkspaceAPI();
