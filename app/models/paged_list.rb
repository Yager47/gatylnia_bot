# A Camerton list reply with a Ще button (Camerton::ListPages): whose list
# it is and its filters. "relisten" keeps the seed of its one shuffle, so
# every page comes from the same order.
class PagedList < ApplicationRecord
  belongs_to :chat
  # The member whose list it is (for "що послухати @нік", not the asker).
  belongs_to :user
  # Who sent the command: the only member whose presses turn the pages.
  belongs_to :requested_by, class_name: "User"

  enum :list, { to_listen: "to_listen", relisten: "relisten" }, validate: true

  validates :kind, inclusion: { in: Release.kinds.keys }, allow_nil: true
  validates :seed, presence: true, if: :relisten?
end
