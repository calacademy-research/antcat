# frozen_string_literal: true

require 'rails_helper'

describe DatabaseScripts::NonOriginalCombinationsWithSameNameAsItsProtonym do
  let(:script) { described_class.new }
  let(:protonym) { create :protonym, :species_group, protonym_name_string: 'Atta nitida' }

  context "with results" do
    let!(:taxon) { create :species, name_string: 'Atta nitida', protonym: protonym }

    specify { expect(script.results).to eq [taxon] }

    it_behaves_like "a database script with renderable results"
  end

  context "when the taxon is an unavailable misspelling" do
    let!(:misspelling) do
      create :species, :unavailable_misspelling, name_string: 'Atta nitida', protonym: protonym,
        current_taxon: create(:species)
    end

    it "is reported when the protonym has no original combination" do
      expect(script.results).to eq [misspelling]
    end

    it "is not reported when another taxon of the protonym is the original combination" do
      create :species, :original_combination, name_string: 'Atta nitidus', protonym: protonym

      expect(script.results).to eq []
    end
  end

  context "when a valid taxon has the name of the protonym, but another taxon is the original combination" do
    let!(:taxon) { create :species, name_string: 'Atta nitida', protonym: protonym }

    before { create :species, :original_combination, name_string: 'Atta nitidus', protonym: protonym }

    specify { expect(script.results).to eq [taxon] }
  end
end
