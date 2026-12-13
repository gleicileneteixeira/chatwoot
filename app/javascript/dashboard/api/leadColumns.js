/* global axios */
import ApiClient from './ApiClient';

class LeadColumnsAPI extends ApiClient {
  constructor() {
    super('lead_columns', { accountScoped: true });
  }

  get() {
    return axios.get(this.url);
  }

  create(data) {
    return axios.post(this.url, { lead_column: data });
  }

  update(id, data) {
    return axios.patch(`${this.url}/${id}`, { lead_column: data });
  }

  delete(id) {
    return axios.delete(`${this.url}/${id}`);
  }

  reorder(order) {
    return axios.post(`${this.url}/reorder`, { order });
  }

  setHidden(hidden) {
    return axios.post(`${this.url}/hidden`, { hidden });
  }

  setFixedColors(colors) {
    return axios.post(`${this.url}/colors`, { colors });
  }
}

export default new LeadColumnsAPI();
