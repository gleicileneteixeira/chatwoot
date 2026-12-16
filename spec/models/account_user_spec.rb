# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AccountUser do
  include ActiveJob::TestHelper

  let!(:account_user) { create(:account_user) }
  let!(:inbox) { create(:inbox, account: account_user.account) }

  describe 'notification_settings' do
    it 'gets created with the right default settings' do
      notification_setting = account_user.user.notification_settings.first

      expect(notification_setting.selected_email_flags).to be_empty
      expect(notification_setting.selected_push_flags).to contain_exactly(
        :push_conversation_creation,
        :push_conversation_assignment,
        :push_conversation_mention,
        :push_assigned_conversation_new_message,
        :push_participating_conversation_new_message,
        :push_sla_missed_first_response,
        :push_sla_missed_next_response,
        :push_sla_missed_resolution
      )
      expect(notification_setting.push_conversation_creation?).to be(true)
    end
  end

  describe 'permissions' do
    it 'returns the right permissions' do
      expect(account_user.permissions).to eq(['agent'])
    end

    it 'returns the right permissions for administrator' do
      account_user.administrator!
      expect(account_user.permissions).to eq(['administrator'])
    end
  end

  describe 'agent_permissions' do
    it 'defaults to everything allowed' do
      expect(account_user.allowed_tabs).to eq(AccountUser::AGENT_PERMISSION_TABS)
      expect(account_user.conversation_visibility).to eq('all')
      expect(account_user.deal_visibility).to eq('all')
      expect(account_user.can_delete_deals?).to be(false)
    end

    it 'applies the saved restriction for agents' do
      account_user.update!(agent_permissions: {
                             'tabs' => %w[conversations leads],
                             'conversation_visibility' => 'mine_and_unassigned',
                             'deal_visibility' => 'mine',
                             'can_delete_deals' => true
                           })

      expect(account_user.allowed_tabs).to eq(%w[leads conversations])
      expect(account_user.tab_allowed?('kanban')).to be(false)
      expect(account_user.conversation_visibility).to eq('mine_and_unassigned')
      expect(account_user.deal_visibility).to eq('mine')
      expect(account_user.can_delete_deals?).to be(true)
    end

    it 'never restricts administrators' do
      account_user.update!(agent_permissions: { 'tabs' => %w[leads], 'conversation_visibility' => 'mine' })
      account_user.administrator!

      expect(account_user.allowed_tabs).to eq(AccountUser::AGENT_PERMISSION_TABS)
      expect(account_user.conversation_visibility).to eq('all')
      expect(account_user.can_delete_deals?).to be(true)
    end
  end

  describe 'destroy call agent::destroy service' do
    it 'gets created with the right default settings' do
      create(:conversation, account: account_user.account, assignee: account_user.user, inbox: inbox)
      user = account_user.user

      expect(user.assigned_conversations.count).to eq(1)

      perform_enqueued_jobs do
        account_user.destroy!
      end

      expect(user.assigned_conversations.count).to eq(0)
    end
  end

  describe 'filtered unread count invalidation' do
    let(:account) { create(:account) }
    let(:user) { create(:user) }
    let(:invalidator) { instance_double(Conversations::UnreadCounts::FilteredCountInvalidator, user_visibility_changed!: true) }

    before do
      allow(Conversations::UnreadCounts::FilteredCountInvalidator).to receive(:new).and_return(invalidator)
      allow(Rails.configuration.dispatcher).to receive(:dispatch)
    end

    it 'invalidates filtered counts when the user is added to an account' do
      create(:account_user, account: account, user: user)

      expect(invalidator).to have_received(:user_visibility_changed!).with(user_id: user.id)
    end

    it 'invalidates filtered counts when the user role changes' do
      account_user = create(:account_user, account: account, user: user)

      account_user.update!(role: :administrator)

      expect(invalidator).to have_received(:user_visibility_changed!).with(user_id: user.id).twice
      expect(Rails.configuration.dispatcher).to have_received(:dispatch).with(
        'account.cache_invalidated',
        kind_of(Time),
        account: account,
        cache_keys: account.cache_keys
      )
    end

    it 'invalidates filtered counts when the user is removed from an account' do
      account_user = create(:account_user, account: account, user: user)

      account_user.destroy!

      expect(invalidator).to have_received(:user_visibility_changed!).with(user_id: user.id).twice
    end
  end

  describe 'blocked phones (números sem acesso)' do
    it 'matches with or without country code, mask and the ninth digit' do
      account_user.update!(agent_permissions: { 'blocked_phones' => ['(31) 98888-7777'] })
      contact = create(:contact, account: account_user.account, phone_number: '+5531988887777')
      old_format = create(:contact, account: account_user.account, phone_number: '+553188887777')
      other = create(:contact, account: account_user.account, phone_number: '+5531977776666')

      expect(account_user.blocked_contact?(contact)).to be(true)
      expect(account_user.blocked_contact?(old_format)).to be(true)
      expect(account_user.blocked_contact?(other)).to be(false)
      expect(account_user.blocked_contact_ids).to contain_exactly(contact.id, old_format.id)
    end

    it 'never blocks an administrator' do
      account_user.update!(role: :administrator, agent_permissions: { 'blocked_phones' => ['31988887777'] })
      contact = create(:contact, account: account_user.account, phone_number: '+5531988887777')

      expect(account_user.blocked_phones).to eq([])
      expect(account_user.blocked_contact?(contact)).to be(false)
    end
  end
end
