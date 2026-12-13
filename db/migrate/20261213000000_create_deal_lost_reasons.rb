# frozen_string_literal: true

class CreateDealLostReasons < ActiveRecord::Migration[7.1]
  # Motivos que eram fixos no código viram cadastro inicial de cada conta
  # existente, para nada mudar na tela no dia da atualização. "Outro"
  # continua sendo a opção de texto livre da gaveta, fora do cadastro.
  DEFAULT_REASONS = [
    'Não aprovado', 'Desistiu', 'Fechou com outro banco',
    'Sem margem', 'Documento incompleto'
  ].freeze

  def up
    create_table :deal_lost_reasons do |t|
      t.references :account, null: false, foreign_key: true
      t.string :name, null: false
      t.boolean :active, null: false, default: true
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_index :deal_lost_reasons, %i[account_id position]
    add_index :deal_lost_reasons, 'account_id, lower(name)',
              unique: true, name: 'index_deal_lost_reasons_on_account_and_name'

    execute <<~SQL
      INSERT INTO deal_lost_reasons (account_id, name, active, position, created_at, updated_at)
      SELECT accounts.id, reasons.name, TRUE, reasons.position, NOW(), NOW()
      FROM accounts
      CROSS JOIN (VALUES #{DEFAULT_REASONS.each_with_index.map { |name, i| "('#{name}', #{i + 1})" }.join(', ')})
        AS reasons(name, position)
    SQL
  end

  def down
    drop_table :deal_lost_reasons
  end
end
