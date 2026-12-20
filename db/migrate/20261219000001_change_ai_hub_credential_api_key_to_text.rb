# frozen_string_literal: true

# A chave é guardada cifrada (ActiveRecord Encryption): o envelope cifrado é
# bem maior que a chave original e pode passar dos 255 caracteres da coluna
# string, fazendo o salvar falhar. Texto não tem esse teto.
class ChangeAiHubCredentialApiKeyToText < ActiveRecord::Migration[7.1]
  def change
    change_column :ai_hub_credentials, :api_key, :text, null: false, default: ''
  end
end
