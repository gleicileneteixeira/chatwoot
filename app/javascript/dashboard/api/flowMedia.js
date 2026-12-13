/* global axios */
import ApiClient from './ApiClient';

class FlowMediaAPI extends ApiClient {
  constructor() {
    super('flow_media', { accountScoped: true });
  }

  create(data) {
    return axios.post(this.url, data);
  }
}

export default new FlowMediaAPI();
