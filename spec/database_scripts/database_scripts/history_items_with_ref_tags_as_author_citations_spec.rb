# frozen_string_literal: true

require 'rails_helper'

describe DatabaseScripts::HistoryItemsWithRefTagsAsAuthorCitations do
  let(:script) { described_class.new }
  let(:reference) { create :any_reference }
  let(:species) { create :species }
  let(:misspelling) { create :species, :unavailable_misspelling, current_taxon: species }

  def create_item taxt
    create :history_item, :taxt, taxt: taxt, protonym: species.protonym
  end

  context "with results" do
    let!(:history_item) { create_item "Senior synonym of {tax #{species.id}} {ref #{reference.id}}: 1" }

    specify { expect(script.results).to eq [history_item] }

    it_behaves_like "a database script with renderable results"
  end

  it "does not report the reference that misspelled a name" do
    create_item "[Note: {tax #{misspelling.id}} {ref #{reference.id}}: 211, is a subsequent misspelling.]"

    expect(script.results).to eq []
  end

  it "reports an item that cites a misspelling and another name" do
    history_item = create_item <<~TAXT.squish
      {tax #{misspelling.id}} {ref #{reference.id}}: 211, and {tax #{species.id}} {ref #{reference.id}}: 212
    TAXT

    expect(script.results).to eq [history_item]
  end
end
