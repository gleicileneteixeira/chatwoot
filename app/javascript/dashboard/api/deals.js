/* global axios */
import ApiClient from './ApiClient';

class DealsAPI extends ApiClient {
  constructor() {
    super('deals', { accountScoped: true });
  }

  getByPipeline(pipelineId) {
    return axios.get(`${this.url}?pipeline_id=${pipelineId}`);
  }

  // Quadro/lista paginado: 15 por etapa + totais reais por etapa.
  // Com stageId/offset, traz a página seguinte só daquela etapa.
  getBoardPage(pipelineId, params = {}) {
    return axios.get(this.url, {
      params: { pipeline_id: pipelineId, paginated: 1, per_stage: 15, ...params },
    });
  }

  getByContact(contactId) {
    return axios.get(`${this.url}?contact_id=${contactId}`);
  }

  getLtv() {
    return axios.get(`${this.url}/ltv`);
  }

  getMetrics(pipelineId, days) {
    return axios.get(`${this.url}/metrics`, {
      params: { pipeline_id: pipelineId, days },
    });
  }

  exportCsv(pipelineId, status) {
    return axios.get(`${this.url}/export.csv`, {
      params: { pipeline_id: pipelineId, status },
      responseType: 'blob',
    });
  }

  importTemplate(pipelineId) {
    return axios.get(`${this.url}/import_template.csv`, {
      params: { pipeline_id: pipelineId },
      responseType: 'blob',
    });
  }

  importCsv(formData) {
    return axios.post(`${this.url}/import`, formData);
  }

  markAsWon(id) {
    return axios.post(`${this.url}/${id}/mark_as_won`);
  }

  markAsLost(id, lostReason = '') {
    return axios.post(`${this.url}/${id}/mark_as_lost`, {
      lost_reason: lostReason,
    });
  }
}

export default new DealsAPI();
