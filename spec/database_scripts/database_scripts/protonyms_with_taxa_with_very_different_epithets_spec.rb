# frozen_string_literal: true

require 'rails_helper'

describe DatabaseScripts::ProtonymsWithTaxaWithVeryDifferentEpithets do
  let(:script) { described_class.new }

  context "with results" do
    let(:protonym) { create :protonym, :species_group }

    before do
      create :species, name_string: 'Atta major', protonym: protonym
      create :species, name_string: 'Eciton nigra', protonym: protonym
    end

    specify { expect(script.results).to eq [protonym] }

    it_behaves_like "a database script with renderable results"
  end

  it "does not report the gender forms afer and afra (Cerapachys afer)" do
    protonym = create :protonym, :species_group, id: 160627
    create :species, name_string: 'Cerapachys afer', protonym: protonym
    create :species, name_string: 'Parasyscia afra', protonym: protonym

    expect(script.results).to eq []
  end
end
