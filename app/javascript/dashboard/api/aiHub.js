/* global axios */
import ApiClient from './ApiClient';

class AiHubAPI extends ApiClient {
  constructor() {
    super('ai_hub_credentials', { accountScoped: true });
  }

  create(payload) {
    return axios.post(this.url, { ai_hub_credential: payload });
  }

  update(id, payload) {
    return axios.patch(`${this.url}/${id}`, { ai_hub_credential: payload });
  }

  updateSettings(freeOnly) {
    return axios.patch(`${this.url}/update_settings`, { free_only: freeOnly });
  }

  testConnection(id) {
    return axios.post(`${this.url}/${id}/test_connection`);
  }

  discoverModels(id) {
    return axios.post(`${this.url}/${id}/discover_models`);
  }

  getModels(credentialId) {
    return axios.get(`${this.url}/${credentialId}/ai_hub_models`);
  }

  getRescueConfigs() {
    return axios.get(`${this.baseUrl()}/ai_rescue_configs`);
  }

  createRescueConfig(payload) {
    return axios.post(`${this.baseUrl()}/ai_rescue_configs`, {
      ai_rescue_config: payload,
    });
  }

  updateRescueConfig(id, payload) {
    return axios.patch(`${this.baseUrl()}/ai_rescue_configs/${id}`, {
      ai_rescue_config: payload,
    });
  }

  deleteRescueConfig(id) {
    return axios.delete(`${this.baseUrl()}/ai_rescue_configs/${id}`);
  }

  uploadRescueDocument(id, file) {
    const formData = new FormData();
    formData.append('file', file);
    return axios.post(
      `${this.baseUrl()}/ai_rescue_configs/${id}/upload_document`,
      formData
    );
  }

  addRescueSheets(id, sourceUrl) {
    return axios.post(`${this.baseUrl()}/ai_rescue_configs/${id}/add_sheets`, {
      source_url: sourceUrl,
    });
  }

  refreshRescueDocument(id, documentId) {
    return axios.post(
      `${this.baseUrl()}/ai_rescue_configs/${id}/refresh_document`,
      { document_id: documentId }
    );
  }

  deleteRescueDocument(id, documentId) {
    return axios.delete(
      `${this.baseUrl()}/ai_rescue_configs/${id}/destroy_document`,
      { data: { document_id: documentId } }
    );
  }

  getRescueLogs(id) {
    return axios.get(`${this.baseUrl()}/ai_rescue_configs/${id}/logs`);
  }

  baseUrl() {
    return this.url.replace(/\/ai_hub_credentials$/, '');
  }

  updateModel(credentialId, id, payload) {
    return axios.patch(`${this.url}/${credentialId}/ai_hub_models/${id}`, {
      ai_hub_model: payload,
    });
  }
}

export default new AiHubAPI();
