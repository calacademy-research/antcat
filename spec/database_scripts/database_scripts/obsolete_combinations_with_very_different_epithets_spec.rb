# frozen_string_literal: true

require 'rails_helper'

describe DatabaseScripts::ObsoleteCombinationsWithVeryDifferentEpithets do
  let(:script) { described_class.new }

  context "with results" do
    let!(:taxon) do
      create :species, :obsolete_combination, name_string: 'Atta major',
        current_taxon: create(:species, name_string: 'Eciton nigra')
    end

    specify { expect(script.results).to eq [taxon] }

    it_behaves_like "a database script with renderable results"
  end

  it "does not report the gender forms afer and afra (Parasyscia afra)" do
    create :species, :obsolete_combination, name_string: 'Cerapachys afer',
      current_taxon: create(:species, id: 507529, name_string: 'Parasyscia afra')

    expect(script.results).to eq []
  end
end
