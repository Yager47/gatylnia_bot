require "rails_helper"

RSpec.describe GuessGame do
  it "needs six different option releases, the answer among them" do
    game = build(:guess_game)
    expect(game).to be_valid

    game.option_release_ids = game.option_release_ids.first(5)
    expect(game).not_to be_valid

    game.option_release_ids = [ *game.option_release_ids, game.option_release_ids.first ]
    expect(game).not_to be_valid

    game.option_release_ids = create_list(:release, 6).map(&:id)
    expect(game).not_to be_valid
  end

  it "lists the options in button order" do
    game = create(:guess_game)
    game.update!(option_release_ids: game.option_release_ids.reverse)

    expect(game.options.map(&:id)).to eq(game.option_release_ids)
  end

  it "keeps the round when its review is deleted" do
    review = create(:review)
    game = create(:guess_game, review: review, chat: review.chat)

    review.destroy!

    expect(game.reload.review_id).to be_nil
  end
end
