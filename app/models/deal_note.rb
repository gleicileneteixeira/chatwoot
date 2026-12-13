# == Schema Information
#
# Table name: deal_notes
#
#  id         :bigint           not null, primary key
#  body       :text             default(""), not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  account_id :bigint           not null
#  deal_id    :bigint           not null
#  user_id    :bigint           not null
#
# Indexes
#
#  index_deal_notes_on_account_id        (account_id)
#  index_deal_notes_on_deal_id           (deal_id)
#  index_deal_notes_on_deal_id_and_created_at  (deal_id,created_at)
#  index_deal_notes_on_user_id           (user_id)
#
class DealNote < ApplicationRecord
  belongs_to :account
  belongs_to :deal
  belongs_to :user
  has_many_attached :attachments

  validates :body, presence: true, unless: -> { attachments.attached? }
  validate :deal_belongs_to_account

  scope :ordered, -> { order(created_at: :desc) }

  private

  def deal_belongs_to_account
    return if deal.blank? || account.blank?
    return if deal.account_id == account_id

    errors.add(:deal, 'must belong to the same account')
  end
end
