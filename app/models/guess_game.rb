# One round of "вгадай реліз" (Camerton::GuessRelease). Only the player (user)
# answers it; answered rounds make their tally in the chat.
class GuessGame < ApplicationRecord
  OPTIONS = 6

  belongs_to :chat
  belongs_to :user
  # Nil once the review was deleted ("видали мою оцінку") or merged away.
  belongs_to :review, optional: true
  # The right answer.
  belongs_to :release
  belongs_to :chosen_release, class_name: "Release", optional: true

  validates :review_text, presence: true
  validate :options_include_the_answer

  scope :answered, -> { where.not(answered_at: nil) }

  def answered?
    answered_at.present?
  end

  # The option releases in button order, in one query.
  def options
    releases = Release.where(id: option_release_ids).index_by(&:id)
    option_release_ids.map { |id| releases.fetch(id) }
  end

  private

  def options_include_the_answer
    return if option_release_ids.to_a.size == OPTIONS && option_release_ids.uniq.size == OPTIONS && option_release_ids.include?(release_id)

    errors.add(:option_release_ids, "must be #{OPTIONS} different releases, the answer among them")
  end
end
