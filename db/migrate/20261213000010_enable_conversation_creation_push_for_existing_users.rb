# frozen_string_literal: true

class EnableConversationCreationPushForExistingUsers < ActiveRecord::Migration[7.1]
  # push_conversation_creation entrou no padrão (DEFAULT_PUSH_FLAGS) depois
  # que as contas já existiam: quem já tinha configuração salva ficou sem a
  # flag e a primeira mensagem de uma conversa nova nunca subia a janelinha
  # do navegador (nem criava a notificação, se o email também estivesse
  # desligado). Liga a flag para quem já existe; quem não quiser desliga nas
  # preferências do perfil. Bit 1 = conversation_creation (FlagShihTzu).
  def up
    execute 'UPDATE notification_settings SET push_flags = push_flags | 1 WHERE (push_flags & 1) = 0'
  end

  def down
    # Sem volta: não dá para saber quem tinha desligado de propósito.
  end
end
