/* global axios */
import ApiClient from './ApiClient';

class DealLostReasonsAPI extends ApiClient {
  constructor() {
    super('deal_lost_reasons', { accountScoped: true });
  }

  get(params = {}) {
    return axios.get(this.url, { params });
  }

  create(data) {
    return axios.post(this.url, { deal_lost_reason: data });
  }

  update(id, data) {
    return axios.patch(`${this.url}/${id}`, { deal_lost_reason: data });
  }

  delete(id) {
    return axios.delete(`${this.url}/${id}`);
  }
}

export default new DealLostReasonsAPI();
