require 'rails_helper'

RSpec.describe 'Contact Merge Action API', type: :request do
  let(:account) { create(:account) }
  let!(:base_contact) { create(:contact, account: account) }
  let!(:mergee_contact) { create(:contact, account: account) }

  describe 'POST /api/v1/accounts/{account.id}/actions/contact_merge' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/actions/contact_merge"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:agent) { create(:user, account: account, role: :administrator) }
      let(:merge_action) { double }

      before do
        allow(ContactMergeAction).to receive(:new).and_return(merge_action)
        allow(merge_action).to receive(:perform)
      end

      it 'merges two contacts by calling contact merge action' do
        post "/api/v1/accounts/#{account.id}/actions/contact_merge",
             params: { base_contact_id: base_contact.id, mergee_contact_id: mergee_contact.id },
             headers: agent.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['id']).to eq(base_contact.id)
        expected_params = { account: account, base_contact: base_contact, mergee_contact: mergee_contact }
        expect(ContactMergeAction).to have_received(:new).with(expected_params)
        expect(merge_action).to have_received(:perform)
      end
    end

    context 'when it is an agent (not administrator)' do
      let(:agent) { create(:user, account: account, role: :agent) }

      it 'does not merge contacts' do
        post "/api/v1/accounts/#{account.id}/actions/contact_merge",
             params: { base_contact_id: base_contact.id, mergee_contact_id: mergee_contact.id },
             headers: agent.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:unauthorized)
        expect(Contact.exists?(mergee_contact.id)).to be(true)
      end
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/actions/contact_merge/preview' do
    let(:admin) { create(:user, account: account, role: :administrator) }

    it 'returns counts of what moves along for an administrator' do
      create(:conversation, contact: mergee_contact)
      get "/api/v1/accounts/#{account.id}/actions/contact_merge/preview",
          params: { base_contact_id: base_contact.id, mergee_contact_id: mergee_contact.id },
          headers: admin.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:success)
      expect(response.parsed_body['conversations_count']).to eq(1)
      expect(response.parsed_body['deals_count']).to eq(0)
      expect(response.parsed_body['mergee_contact']['id']).to eq(mergee_contact.id)
    end

    it 'returns unauthorized for an agent' do
      agent = create(:user, account: account, role: :agent)
      get "/api/v1/accounts/#{account.id}/actions/contact_merge/preview",
          params: { base_contact_id: base_contact.id, mergee_contact_id: mergee_contact.id },
          headers: agent.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
