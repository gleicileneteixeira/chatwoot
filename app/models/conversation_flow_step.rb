# == Schema Information
#
# Table name: conversation_flow_steps
#
#  id                   :bigint           not null, primary key
#  block_type           :string           default("send_text"), not null
#  position             :integer          default(1), not null
#  config               :jsonb            not null
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  conversation_flow_id :bigint           not null
#  next_step_id         :bigint
#  true_step_id         :bigint
#  false_step_id        :bigint
#
# Indexes
#
#  index_conversation_flow_steps_on_conversation_flow_id_and_position  (conversation_flow_id,position)
#
class ConversationFlowStep < ApplicationRecord
  belongs_to :conversation_flow
  belongs_to :next_step, class_name: 'ConversationFlowStep', optional: true
  belongs_to :true_step, class_name: 'ConversationFlowStep', optional: true
  belongs_to :false_step, class_name: 'ConversationFlowStep', optional: true

  # Blocos da parte 1. Agente de IA e Base de Conhecimento
  # chegam na parte 3. Cada bloco de ação reutiliza o
  # endpoint/serviço que o Chatwoot já tem para aquela ação.
  BLOCK_TYPES = %w[
    start send_text send_file condition switch delay change_status
    add_labels remove_labels assign_agent unassign_agent assign_team
    unassign_team resolve_conversation reopen_conversation
    snooze_conversation send_private_note send_webhook ai_agent
    wait_reply capture_input move_deal_stage create_deal
    add_contact_labels remove_contact_labels notify_agent
    send_audio set_variable send_buttons send_list
    move_lead_column remove_lead_column win_deal lose_deal
    create_deal_task add_deal_participant assign_deal_agent
    set_deal_priority apply_sla set_conversation_priority run_macro
    read_json http_request ai_extract send_email
  ].freeze

  validates :block_type, inclusion: { in: BLOCK_TYPES }

  before_validation :assign_position, on: :create

  # Próximo bloco: a linhazinha desenhada à mão (next/true/false)
  # manda na execução. Sem ligação manual, vale a ordem dos blocos
  # (fluxos antigos continuam iguais). Apagar a linhazinha no quadro
  # marca *_no_next no config: aquele caminho termina ali, em vez de
  # voltar para a ordem sozinho.
  def next_after(condition_result = nil)
    if block_type == 'condition' && condition_result == true
      return true_step if true_step.present?
      return nil if config['true_no_next']

      return next_step || next_in_order
    end
    if block_type == 'condition' && condition_result == false
      return false_step if false_step.present?
      return nil if config['false_no_next']

      return next_step || next_in_order
    end
    return next_step if next_step.present?
    return nil if config['no_next']

    next_in_order
  end

  def manual_link?(condition_result = nil)
    return true_step.present? if block_type == 'condition' && condition_result == true
    return false_step.present? if block_type == 'condition' && condition_result == false

    next_step.present?
  end

  def next_in_order
    conversation_flow.steps.where('position > ?', position).first
  end

  private

  def assign_position
    self.position ||= (conversation_flow&.steps&.maximum(:position) || 0) + 1
  end
end
