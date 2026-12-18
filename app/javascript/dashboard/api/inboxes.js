/* global axios */
import CacheEnabledApiClient from './CacheEnabledApiClient';

class Inboxes extends CacheEnabledApiClient {
  constructor() {
    super('inboxes', { accountScoped: true });
  }

  // eslint-disable-next-line class-methods-use-this
  get cacheModelName() {
    return 'inbox';
  }

  getCampaigns(inboxId) {
    return axios.get(`${this.url}/${inboxId}/campaigns`);
  }

  deleteInboxAvatar(inboxId) {
    return axios.delete(`${this.url}/${inboxId}/avatar`);
  }

  getAgentBot(inboxId) {
    return axios.get(`${this.url}/${inboxId}/agent_bot`);
  }

  setAgentBot(inboxId, botId) {
    return axios.post(`${this.url}/${inboxId}/set_agent_bot`, {
      agent_bot: botId,
    });
  }

  syncTemplates(inboxId) {
    return axios.post(`${this.url}/${inboxId}/sync_templates`);
  }

  createCSATTemplate(inboxId, template) {
    return axios.post(`${this.url}/${inboxId}/csat_template`, {
      template,
    });
  }

  getCSATTemplateStatus(inboxId) {
    return axios.get(`${this.url}/${inboxId}/csat_template`);
  }

  analyzeCSATTemplateUtility(inboxId, template) {
    return axios.post(`${this.url}/${inboxId}/csat_template/analyze`, {
      template,
    });
  }

  resetSecret(inboxId) {
    return axios.post(`${this.url}/${inboxId}/reset_secret`);
  }

  resetHmacToken(inboxId) {
    return axios.post(`${this.url}/${inboxId}/reset_hmac_token`);
  }

  retryTiktokLiteRegistration(inboxId) {
    return axios.post(
      `${this.url}/${inboxId}/retry_tiktok_lite_registration`
    );
  }

  getTiktokLiteLoginState(inboxId) {
    return axios.get(`${this.url}/${inboxId}/tiktok_lite_login_state`);
  }

  requestTiktokLiteLoginQr(inboxId) {
    return axios.post(`${this.url}/${inboxId}/tiktok_lite_login_qr`);
  }

  requestTiktokLiteLoginEmail(inboxId) {
    return axios.post(`${this.url}/${inboxId}/tiktok_lite_login_email`);
  }

  submitTiktokLiteLoginCode(inboxId, code) {
    return axios.post(`${this.url}/${inboxId}/tiktok_lite_login_code`, {
      code,
    });
  }

  submitTiktokLiteLoginTap(inboxId, tap) {
    return axios.post(`${this.url}/${inboxId}/tiktok_lite_login_tap`, tap);
  }

  // A imagem do quebra-cabeça vem como bytes crus; baixar com o axios
  // (com o token de login) em vez de <img src>, porque a tag <img>
  // não manda o token e o servidor devolve 401.
  getTiktokLiteLoginPuzzle(inboxId) {
    return axios.get(`${this.url}/${inboxId}/tiktok_lite_login_puzzle`, {
      responseType: 'blob',
    });
  }

  getTiktokLiteBridgePageUrl(inboxId) {
    return axios.get(
      `${this.url}/${inboxId}/tiktok_lite_bridge_page_url`
    );
  }

  retryWhatsappLiteSession(inboxId) {
    return axios.post(
      `${this.url}/${inboxId}/retry_whatsapp_lite_session`
    );
  }

  getWhatsappLiteLoginState(inboxId) {
    return axios.get(`${this.url}/${inboxId}/whatsapp_lite_login_state`);
  }

  requestWhatsappLiteLoginQr(inboxId) {
    return axios.post(`${this.url}/${inboxId}/whatsapp_lite_login_qr`);
  }

  logoutWhatsappLite(inboxId) {
    return axios.post(`${this.url}/${inboxId}/whatsapp_lite_logout`);
  }

  enableWhatsappCalling(inboxId) {
    return axios.post(`${this.url}/${inboxId}/enable_whatsapp_calling`);
  }

  disableWhatsappCalling(inboxId) {
    return axios.post(`${this.url}/${inboxId}/disable_whatsapp_calling`);
  }

  setInboundCalls(inboxId, enabled) {
    return axios.post(`${this.url}/${inboxId}/set_inbound_calls`, {
      inbound_calls_enabled: enabled,
    });
  }
}

export default new Inboxes();
