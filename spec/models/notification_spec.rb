# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Notification do
  include ActiveJob::TestHelper

  context 'with associations' do
    it { is_expected.to belong_to(:account) }
    it { is_expected.to belong_to(:user) }
  end

  context 'with default order by' do
    it 'sort by primary id desc' do
      notification1 = create(:notification)
      create(:notification)
      notification3 = create(:notification)

      expect(described_class.all.first.id).to eq notification1.id
      expect(described_class.all.last.id).to eq notification3.id
    end
  end

  context 'when push_title is called' do
    it 'returns appropriate title suited for the notification type conversation_creation' do
      notification = create(:notification, notification_type: 'conversation_creation')
      expect(notification.push_message_title).to eq "A conversation (##{notification.primary_actor.display_id}) \
has been created in #{notification.primary_actor.inbox.name}"
    end

    it 'returns appropriate title suited for the notification type conversation_assignment' do
      notification = create(:notification, notification_type: 'conversation_assignment')
      expect(notification.push_message_title).to eq "A conversation (##{notification.primary_actor.display_id}) \
has been assigned to you"
    end

    it 'returns appropriate title suited for the notification type assigned_conversation_new_message' do
      message = create(:message, sender: create(:user), content: Faker::Lorem.paragraphs(number: 2))
      notification = create(:notification, notification_type: 'assigned_conversation_new_message', primary_actor: message.conversation,
                                           secondary_actor: message)

      expect(notification.push_message_title).to eq "A new message is created in conversation (##{notification.primary_actor.display_id})"
    end

    it 'returns appropriate title suited for the notification type assigned_conversation_new_message when attachment message' do
      # checking content nil should be suffice for attachments
      message = create(:message, sender: create(:user), content: nil)
      notification = create(:notification, notification_type: 'assigned_conversation_new_message', primary_actor: message.conversation,
                                           secondary_actor: message)

      expect(notification.push_message_title).to eq "A new message is created in conversation (##{notification.primary_actor.display_id})"
    end

    it 'returns appropriate title suited for the notification type participating_conversation_new_message' do
      message = create(:message, sender: create(:user), content: Faker::Lorem.paragraphs(number: 2))
      notification = create(:notification, notification_type: 'participating_conversation_new_message', primary_actor: message.conversation,
                                           secondary_actor: message)

      expect(notification.push_message_title).to eq "A new message is created in conversation (##{notification.primary_actor.display_id})"
    end

    it 'returns appropriate title suited for the notification type conversation_mention' do
      message = create(:message, sender: create(:user), content: 'Hey [@John](mention://user/1/john), can you check this ticket?')
      notification = create(:notification, notification_type: 'conversation_mention', primary_actor: message.conversation,
                                           secondary_actor: message)

      expect(notification.push_message_title).to eq "You have been mentioned in conversation (##{notification.primary_actor.display_id})"
    end
  end

  context 'when push_message_body is called' do
    it 'returns appropriate body suited for the notification type conversation_creation' do
      conversation = create(:conversation)
      message = create(:message, sender: create(:user), content: Faker::Lorem.paragraphs(number: 2), conversation: conversation)
      notification = create(:notification, notification_type: 'conversation_creation', primary_actor: conversation, secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: #{message.content.truncate_words(10)}"
    end

    it 'returns appropriate body suited for the notification type conversation_assignment' do
      conversation = create(:conversation)
      message = create(:message, sender: create(:user), content: Faker::Lorem.paragraphs(number: 2), conversation: conversation)
      notification = create(:notification, notification_type: 'conversation_assignment', primary_actor: conversation, secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: #{message.content.truncate_words(10)}"
    end

    it 'returns appropriate body suited for the notification type conversation_assignment with outgoing message only' do
      conversation = create(:conversation)
      message = create(:message, sender: create(:user), content: Faker::Lorem.paragraphs(number: 2), message_type: :outgoing,
                                 conversation: conversation)
      notification = create(:notification, notification_type: 'conversation_assignment', primary_actor: conversation, secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: #{message.content.truncate_words(10)}"
    end

    it 'returns appropriate body suited for the notification type assigned_conversation_new_message' do
      conversation = create(:conversation)
      message = create(:message, sender: create(:user), content: Faker::Lorem.paragraphs(number: 2), conversation: conversation)
      notification = create(:notification, notification_type: 'assigned_conversation_new_message', primary_actor: conversation,
                                           secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: #{message.content.truncate_words(10)}"
    end

    it 'returns appropriate body suited for the notification type assigned_conversation_new_message when attachment message' do
      conversation = create(:conversation)
      message = create(:message, sender: create(:user), content: nil, conversation: conversation)
      attachment = message.attachments.new(file_type: :image, account_id: message.account_id)
      attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      message.save!
      notification = create(:notification, notification_type: 'assigned_conversation_new_message', primary_actor: conversation,
                                           secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: Image"
    end

    it 'returns appropriate body suited for the notification type participating_conversation_new_message having multple mention' do
      conversation = create(:conversation)
      message = create(:message, sender: create(:user),
                                 content: 'Hey [@John](mention://user/1/john), [@Alisha Peter](mention://user/2/alisha) can you check this ticket?',
                                 conversation: conversation)
      notification = create(:notification, notification_type: 'participating_conversation_new_message', primary_actor: conversation,
                                           secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: Hey @John, @Alisha Peter can you check this ticket?"
    end

    it 'returns appropriate body suited for the notification type conversation_mention if username contains white space' do
      conversation = create(:conversation)
      message = create(:message, sender: create(:user), content: 'Hey [@John Peter](mention://user/1/john%20K) please check this?',
                                 conversation: conversation)
      notification = create(:notification, notification_type: 'conversation_mention', primary_actor: conversation, secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: Hey @John Peter please check this?"
    end

    it 'returns appropriate body suited for the notification type conversation_mention if username contains emoji' do
      conversation = create(:conversation)
      content = 'Hey [@👍 customer support](mention://team/1/%F0%9F%91%8D%20customer%20support) please check this?'
      message = create(:message, sender: create(:user), content: content, conversation: conversation)
      notification = create(:notification, notification_type: 'conversation_mention', primary_actor: conversation, secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: Hey @👍 customer support please check this?"
    end

    it 'returns appropriate body suited for the notification type conversation_mention if team name contains emoji and spaces' do
      conversation = create(:conversation)
      content = 'Please check [@🚀 Development Team](mention://team/2/%F0%9F%9A%80%20Development%20Team)'
      message = create(:message, sender: create(:user), content: content, conversation: conversation)
      notification = create(:notification, notification_type: 'conversation_mention', primary_actor: conversation, secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: Please check @🚀 Development Team"
    end

    it 'returns appropriate body suited for the notification type conversation_mention with mixed emoji and regular mentions' do
      conversation = create(:conversation)
      content = 'Hey [@John Doe](mention://user/1/John%20Doe) and ' \
                '[@👍 customer support](mention://team/1/%F0%9F%91%8D%20customer%20support) please review'
      message = create(:message, sender: create(:user), content: content, conversation: conversation)
      notification = create(:notification, notification_type: 'conversation_mention', primary_actor: conversation, secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: Hey @John Doe and @👍 customer support please review"
    end

    it 'returns appropriate body suited for the notification type conversation_mention with special characters in names' do
      conversation = create(:conversation)
      content = 'Please review [@user@domain.com](mention://user/4/user%40domain.com)'
      message = create(:message, sender: create(:user), content: content, conversation: conversation)
      notification = create(:notification, notification_type: 'conversation_mention', primary_actor: conversation, secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: Please review @user@domain.com"
    end

    it 'calls remove duplicate notification job' do
      allow(Notification::RemoveDuplicateNotificationJob).to receive(:perform_later)
      notification = create(:notification, notification_type: 'conversation_mention')
      expect(Notification::RemoveDuplicateNotificationJob).to have_received(:perform_later).with(notification)
    end
  end

  context 'when browser push data is called' do
    it 'uses the contact name as browser push title and message content as body' do
      contact = create(:contact, name: 'Breno Duraes')
      conversation = create(:conversation, contact: contact)
      message = create(:message, sender: contact, content: 'Mensagem importante para validar o preview', conversation: conversation)
      notification = create(:notification, notification_type: 'assigned_conversation_new_message', primary_actor: conversation,
                                           secondary_actor: message)

      expect(notification.browser_push_title).to eq 'Breno Duraes'
      expect(notification.browser_push_body).to eq 'Mensagem importante para validar o preview'
    end

    it 'uses the group title as browser push title and keeps sender name in the body' do
      contact = create(:contact, name: 'Breno Duraes')
      conversation = create(:conversation, group: true, group_title: 'Grupo Comercial')
      message = create(:message, sender: contact, content: 'Mensagem do grupo para validar o preview', conversation: conversation)
      notification = create(:notification, notification_type: 'assigned_conversation_new_message', primary_actor: conversation,
                                           secondary_actor: message)

      expect(notification.browser_push_title).to eq 'Grupo Comercial'
      expect(notification.browser_push_body).to eq 'Breno Duraes: Mensagem do grupo para validar o preview'
      # Push do celular (FCM) e lista usam o mesmo título: nome do grupo.
      expect(notification.push_message_title).to eq 'Grupo Comercial'
      expect(notification.push_message_body).to eq 'Breno Duraes: Mensagem do grupo para validar o preview'
    end
  end

  context 'when preview_message_body is called' do
    it 'shows the last real message of the conversation, while push keeps the incoming one' do
      contact = create(:contact)
      conversation = create(:conversation, contact: contact)
      incoming = create(:message, sender: contact, content: 'Pergunta do contato', conversation: conversation)
      notification = create(:notification, notification_type: 'assigned_conversation_new_message', primary_actor: conversation,
                                           secondary_actor: incoming)
      agent = create(:user)
      create(:message, sender: agent, content: 'Resposta enviada depois', message_type: :outgoing, conversation: conversation)

      expect(notification.preview_message_body).to eq "#{agent.name}: Resposta enviada depois"
      expect(notification.push_message_body).to eq "#{contact.name}: Pergunta do contato"
      expect(notification.browser_push_body).to eq 'Pergunta do contato'
    end

    it 'keeps the mention text for mention notifications' do
      conversation = create(:conversation)
      mention = create(:message, sender: create(:user), content: 'Hey [@John](mention://user/1/john), check this?',
                                 conversation: conversation, private: true)
      notification = create(:notification, notification_type: 'conversation_mention', primary_actor: conversation,
                                           secondary_actor: mention)
      create(:message, sender: create(:user), content: 'Mensagem posterior', message_type: :outgoing, conversation: conversation)

      expect(notification.preview_message_body).to eq notification.push_message_body
    end
  end

  context 'when fcm push data' do
    it 'returns correct data for primary actor conversation' do
      notification = create(:notification, notification_type: 'conversation_creation')
      expect(notification.fcm_push_data[:primary_actor]).to eq({
                                                                 'id' => notification.primary_actor.display_id
                                                               })
    end

    it 'returns correct data for primary actor message' do
      message = create(:message, sender: create(:user), content: Faker::Lorem.paragraphs(number: 2))
      notification = create(:notification, notification_type: 'assigned_conversation_new_message', primary_actor: message.conversation,
                                           secondary_actor: message)
      expect(notification.fcm_push_data[:primary_actor]).to eq({
                                                                 'id' => notification.primary_actor.display_id
                                                               })
    end
  end

  context 'when primary actor is deleted' do
    let!(:conversation) { create(:conversation) }

    it 'clears notifications' do
      notification = create(:notification, notification_type: 'conversation_creation', primary_actor: conversation)
      perform_enqueued_jobs do
        conversation.inbox.destroy!
      end

      expect { notification.reload }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end
  context 'identified title/body (nome, @, canal/tipo e mensagem)' do
    def notification_for(conversation, message)
      create(:notification, notification_type: 'assigned_conversation_new_message',
                            primary_actor: conversation, secondary_actor: message)
    end

    it 'TikTok DM: título com nome, @ e tipo; corpo com a mensagem' do
      contact = create(:contact, name: 'Maria', additional_attributes: { 'tiktok_username' => 'maria.cnh' })
      conversation = create(:conversation, contact: contact,
                                           additional_attributes: { 'tiktok_kind' => 'dm', 'tiktok_username' => 'maria.cnh' })
      message = create(:message, conversation: conversation, sender: contact, content: 'Oi, quero o kit')
      notification = notification_for(conversation, message)

      expect(notification.identified_title).to eq 'Maria (@maria.cnh) • TikTok DM'
      expect(notification.identified_body).to eq 'Oi, quero o kit'
      expect(notification.browser_push_title).to eq notification.identified_title
    end

    it 'TikTok comentário: título diz Comentário e corpo junta o vídeo' do
      contact = create(:contact, name: 'Maria', additional_attributes: { 'social_profiles' => { 'tiktok' => 'maria.cnh' } })
      conversation = create(:conversation, contact: contact,
                                           additional_attributes: { 'tiktok_kind' => 'comment', 'tiktok_comment_id' => 'c1',
                                                                    'tiktok_video_id' => 'v1', 'tiktok_video_title' => 'Placas de advertência' })
      message = create(:message, conversation: conversation, sender: contact, content: 'Cai na prova?')
      notification = notification_for(conversation, message)

      expect(notification.identified_title).to eq 'Maria (@maria.cnh) • TikTok Comentário'
      expect(notification.identified_body).to eq 'Cai na prova? • Vídeo: Placas de advertência'
    end

    it 'TikTok sem origem da ponte: cai para nome + caixa, sem inventar tipo' do
      contact = create(:contact, name: 'Maria')
      conversation = create(:conversation, contact: contact)
      conversation.inbox.update_column(:channel_type, 'Channel::TiktokLite')
      message = create(:message, conversation: conversation, sender: contact, content: 'Oi')
      notification = notification_for(conversation, message)

      expect(notification.identified_title).to eq "Maria • #{conversation.inbox.name}"
      expect(notification.identified_title).not_to include('DM')
      expect(notification.identified_title).not_to include('Comentário')
    end

    it 'canal comum (WhatsApp): título só o nome, corpo a mensagem, sem regressão' do
      contact = create(:contact, name: 'João')
      conversation = create(:conversation, contact: contact)
      message = create(:message, conversation: conversation, sender: contact, content: 'Bom dia')
      notification = notification_for(conversation, message)

      expect(notification.identified_title).to eq 'João'
      expect(notification.identified_body).to eq 'Bom dia'
    end

    it 'grupo: título continua o nome do grupo e corpo com quem mandou' do
      contact = create(:contact, name: 'Maria')
      conversation = create(:conversation, contact: contact, group: true)
      conversation.define_singleton_method(:group_title) { 'Grupo Comercial' }
      message = create(:message, conversation: conversation, sender: contact, content: 'Oi')
      notification = notification_for(conversation, message)

      expect(notification.identified_title).to eq 'Grupo Comercial'
      expect(notification.identified_body).to eq 'Maria: Oi'
    end
  end
  context 'avisos do sistema (SYSTEM_TYPES)' do
    it 'define os tipos de sistema e system? reconhece cada um' do
      expect(described_class::SYSTEM_TYPES).to eq %w[inbox_send_failed inbox_disconnected task_due_soon
                                                     task_overdue lead_stale deal_stale]
      described_class::SYSTEM_TYPES.each do |type|
        expect(build(:notification, notification_type: type).system?).to be(true)
      end
      expect(build(:notification, notification_type: 'conversation_creation').system?).to be(false)
    end

    it 'título/corpo do push e identificado vêm do meta, sem conversa' do
      notification = create(:notification, notification_type: 'task_overdue',
                                           meta: { 'title' => 'Agendamento vencido', 'body' => 'Maria • Ligar' })
      expect(notification.browser_push_title).to eq 'Agendamento vencido'
      expect(notification.browser_push_body).to eq 'Maria • Ligar'
      expect(notification.identified_title).to eq 'Agendamento vencido'
      expect(notification.identified_body).to eq 'Maria • Ligar'
    end

    it 'system_unread_count_for conta só avisos do sistema não lidos' do
      user = create(:user)
      account = create(:account)
      create(:notification, user: user, account: account, notification_type: 'task_due_soon', read_at: nil)
      create(:notification, user: user, account: account, notification_type: 'conversation_creation', read_at: nil)
      expect(described_class.system_unread_count_for(user, account)).to eq 1
    end
  end
end
