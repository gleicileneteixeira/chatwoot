/* global axios */
import ApiClient from './ApiClient';

const buildCampaignFormData = campaign => {
  const formData = new FormData();
  Object.entries(campaign).forEach(([key, value]) => {
    if (value === undefined || value === null) return;
    if (key === 'mediaFile') {
      formData.append('campaign[media]', value);
      return;
    }
    if (['audience', 'template_params', 'trigger_rules', 'message_steps', 'sender_inbox_ids', 'send_window'].includes(key)) {
      formData.append(`campaign[${key}]`, JSON.stringify(value));
      return;
    }
    formData.append(`campaign[${key}]`, value);
  });
  return formData;
};

class CampaignsAPI extends ApiClient {
  constructor() {
    super('campaigns', { accountScoped: true });
  }

  create(data) {
    if (data?.mediaFile) {
      const payload = buildCampaignFormData(data);
      return axios.post(this.url, payload, {
        headers: { 'Content-Type': 'multipart/form-data' },
      });
    }
    return axios.post(this.url, data);
  }

  duplicate(id) {
    return axios.post(`${this.url}/${id}/duplicate`);
  }

  importPreview(file) {
    const formData = new FormData();
    formData.append('file', file);
    return axios.post(`${this.url}/import_preview`, formData, {
      headers: { 'Content-Type': 'multipart/form-data' },
    });
  }

  logs(id, { status, page } = {}) {
    return axios.get(`${this.url}/${id}/logs`, { params: { status, page } });
  }

  pause(id) {
    return axios.post(`${this.url}/${id}/pause`);
  }

  resume(id) {
    return axios.post(`${this.url}/${id}/resume`);
  }

  cancel(id) {
    return axios.post(`${this.url}/${id}/cancel`);
  }
}

export default new CampaignsAPI();
