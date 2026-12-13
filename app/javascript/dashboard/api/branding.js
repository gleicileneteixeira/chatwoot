/* global axios */
import ApiClient from './ApiClient';

class BrandingAPI extends ApiClient {
  constructor() {
    super('branding', { accountScoped: true });
  }

  show() {
    return axios.get(this.url);
  }

  update(formData) {
    return axios.patch(this.url, formData, {
      headers: { 'Content-Type': 'multipart/form-data' },
    });
  }
}

export default new BrandingAPI();
