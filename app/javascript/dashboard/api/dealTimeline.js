/* global axios */
import ApiClient from './ApiClient';

class DealTimelineAPI extends ApiClient {
  constructor() {
    super('deals', { accountScoped: true });
  }

  get(dealId, params = {}) {
    return axios.get(`${this.url}/${dealId}/timeline`, { params });
  }
}

export default new DealTimelineAPI();
