# frozen_string_literal: true

require 'rails_helper'

describe DatabaseScripts::ProtonymsWithMoreThanOneValidTaxonOrSynonym do
  let(:script) { described_class.new }

  context "with results" do
    let(:protonym) { create :protonym, :species_group }

    before do
      create :species, protonym: protonym
      create :species, :synonym, protonym: protonym, current_taxon: create(:species)
    end

    specify { expect(script.results).to eq [protonym] }

    it_behaves_like "a database script with renderable results"
  end

  context "when a subfamily and its tribe share the protonym" do
    let(:protonym) { create :protonym, :family_group_subfamily_name }

    before do
      create :subfamily, :synonym, protonym: protonym
      create :tribe, protonym: protonym
    end

    specify { expect(script.results).to eq [] }
  end

  context "when a genus and its subgenus share the protonym" do
    let(:protonym) { create :protonym, :genus_group }

    before do
      create :genus, :synonym, protonym: protonym, current_taxon: create(:genus)
      create :subgenus, protonym: protonym
    end

    specify { expect(script.results).to eq [] }
  end
end
