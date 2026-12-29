require "rails_helper"

RSpec.describe Camerton::GuessableBackfill do
  let(:analyzer) { instance_double(Camerton::FeedbackAnalyzer) }

  def review(text: "обкладинка просто жах", **attributes)
    create(:review, **attributes).tap { |review| create(:review_message, review: review, text: text) }
  end

  it "marks only long enough reviews without a score, a summary or an earlier answer" do
    asked = review
    others = [ review(score: 7), review(summary: "каже, що топ"), review(guessable: false), review(text: "ого") ]
    allow(analyzer).to receive(:call)
      .and_return(Camerton::FeedbackAnalyzer::Result.new(review: true, score: 9, summary: "щось", guessable: true))

    expect { |block| described_class.new(analyzer: analyzer).call(&block) }.to yield_with_args(asked)

    expect(asked.reload).to have_attributes(guessable: true, score: nil, summary: nil)
    expect(others.map { |other| other.reload.guessable }).to eq([ nil, nil, false, nil ])
    expect(described_class.reviews).to be_empty
  end
end
