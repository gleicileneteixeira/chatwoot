/* global axios */
import ApiClient from './ApiClient';

class DealNotesAPI extends ApiClient {
  constructor() {
    super('deals', { accountScoped: true });
  }

  get(dealId) {
    return axios.get(`${this.url}/${dealId}/notes`);
  }

  create(dealId, data) {
    if (data.attachments?.length) {
      const formData = new FormData();
      formData.append('deal_note[body]', data.body || '');
      data.attachments.forEach(file =>
        formData.append('deal_note[attachments][]', file)
      );
      return axios.post(`${this.url}/${dealId}/notes`, formData);
    }
    return axios.post(`${this.url}/${dealId}/notes`, { deal_note: data });
  }

  update(dealId, id, data) {
    return axios.patch(`${this.url}/${dealId}/notes/${id}`, {
      deal_note: data,
    });
  }

  delete(dealId, id) {
    return axios.delete(`${this.url}/${dealId}/notes/${id}`);
  }
}

export default new DealNotesAPI();
