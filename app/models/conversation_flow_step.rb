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
    send_audio set_variable
  ].freeze

  validates :block_type, inclusion: { in: BLOCK_TYPES }

  before_validation :assign_position, on: :create

  def next_after(condition_result = nil)
    return true_step if block_type == 'condition' && condition_result == true
    return false_step if block_type == 'condition' && condition_result == false

    next_step || conversation_flow.steps.where('position > ?', position).first
  end

  private

  def assign_position
    self.position ||= (conversation_flow&.steps&.maximum(:position) || 0) + 1
  end
end
