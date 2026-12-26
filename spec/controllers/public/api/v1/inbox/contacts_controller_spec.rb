require 'rails_helper'

RSpec.describe 'Public Inbox Contacts API', type: :request do
  let!(:api_channel) { create(:channel_api) }
  let!(:contact) { create(:contact) }
  let!(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: api_channel.inbox) }

  describe 'POST /public/api/v1/inboxes/{identifier}/contact' do
    it 'creates a contact and return the source id' do
      post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts"

      expect(response).to have_http_status(:success)
      data = response.parsed_body
      expect(data.keys).to include('email', 'id', 'name', 'phone_number', 'pubsub_token', 'source_id')
      expect(data['source_id']).not_to be_nil
      expect(data['pubsub_token']).not_to be_nil
    end

    it 'persists the identifier of the contact' do
      identifier = 'contact-identifier'
      post "/public/api/v1/inboxes/#{api_channel.identifier}/contacts", params: { identifier: identifier }

      expect(response).to have_http_status(:success)
      db_contact = api_channel.account.contacts.find_by(identifier: identifier)
      expect(db_contact).not_to be_nil
    end

    context 'when the inbox is a TiktokLite channel' do
      let!(:account) { create(:account) }
      let!(:tiktok_lite_channel) { Channel::TiktokLite.create!(account: account, webhook_url: 'http://example.com') }
      let!(:tiktok_lite_inbox) { create(:inbox, channel: tiktok_lite_channel, account: account) }

      it 'creates the contact in the Lite inbox without calling the Unoapi merger' do
        expect(tiktok_lite_inbox.channel_type).to eq 'Channel::TiktokLite'
        expect(Whatsapp::Unoapi::GroupParticipantContactMerger).not_to receive(:new)

        post "/public/api/v1/inboxes/#{tiktok_lite_channel.identifier}/contacts",
             params: { source_id: 'tiktok-user-1', name: 'TikTok User',
                       additional_attributes: { tiktok_username: 'tiktok.user', tiktok_chat_id: 'chat-1' } }

        expect(response).to have_http_status(:success)
        created = tiktok_lite_inbox.contact_inboxes.find_by(source_id: 'tiktok-user-1')
        expect(created).to be_present
        expect(created.contact.name).to eq 'TikTok User'
        expect(response.parsed_body['source_id']).to eq 'tiktok-user-1'
        expect(created.contact.additional_attributes['tiktok_username']).to eq 'tiktok.user'
      end

      it 'rejeita aviso de leitura do robô sem criar contato' do
        expect do
          post "/public/api/v1/inboxes/#{tiktok_lite_channel.identifier}/contacts",
               params: { name: 'ATTO: leu lista de conversas 00:15:54' }
        end.not_to change(Contact, :count)
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to eq 'robot_notice'
      end

      it 'rejeita contato sem identificador do TikTok' do
        expect do
          post "/public/api/v1/inboxes/#{tiktok_lite_channel.identifier}/contacts",
               params: { name: 'Ooiii' }
        end.not_to change(Contact, :count)
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to eq 'missing_tiktok_identifier'
      end
    end

    context 'when the channel has no inbox' do
      let!(:orphan_channel) { Channel::Api.create!(account: create(:account), webhook_url: 'http://example.com') }

      it 'returns not found instead of a 500' do
        post "/public/api/v1/inboxes/#{orphan_channel.identifier}/contacts"

        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe 'GET /public/api/v1/inboxes/{identifier}/contact/{source_id}' do
    it 'gets a contact when present' do
      get "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}"

      expect(response).to have_http_status(:success)
      data = response.parsed_body
      expect(data.keys).to include('email', 'id', 'name', 'phone_number', 'pubsub_token', 'source_id')
      expect(data['source_id']).to eq contact_inbox.source_id
      expect(data['pubsub_token']).to eq contact_inbox.pubsub_token
    end
  end

  describe 'PATCH /public/api/v1/inboxes/{identifier}/contact/{source_id}' do
    it 'updates a contact when present' do
      patch "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}",
            params: { name: 'John Smith' }

      expect(response).to have_http_status(:success)
      data = response.parsed_body
      expect(data['name']).to eq 'John Smith'
    end

    it 'does not expose internal contact columns' do
      contact.update!(identifier: 'contact-identifier', custom_attributes: { tier: 'vip' }, additional_attributes: { company_name: 'Acme' })

      patch "/public/api/v1/inboxes/#{api_channel.identifier}/contacts/#{contact_inbox.source_id}",
            params: { name: 'John Smith' }

      expect(response).to have_http_status(:success)
      data = response.parsed_body
      expect(data.keys).to include('email', 'id', 'name', 'phone_number', 'pubsub_token', 'source_id')
      expect(data.keys).not_to include('account_id', 'identifier', 'custom_attributes', 'additional_attributes', 'company_id')
    end
  end
end
