# frozen_string_literal: true

require 'rails_helper'

describe DatabaseScripts::TaxaWithDisagreeingNameParts do
  let(:script) { described_class.new }
  let(:genus) { create :genus, name_string: 'Atta' }
  let(:species) { create :species, name_string: 'Atta mellea', genus: genus }

  def create_subspecies name_string, status
    current_taxon = species if Status.requires_current_taxon?(Status.const_get(status.upcase))
    create :subspecies, status, name_string: name_string, species: species, genus: genus, current_taxon: current_taxon
  end

  describe "the species epithet of a subspecies" do
    it "is reported when it differs from that of its species" do
      subspecies = create_subspecies 'Atta melleus minor', :synonym

      expect(script.species_part_of_subspecies_vs_species).to eq [subspecies]
      expect(script.empty?).to eq false
    end

    it "is not reported when it is the same" do
      create_subspecies 'Atta mellea minor', :synonym

      expect(script.species_part_of_subspecies_vs_species).to eq []
      expect(script.empty?).to eq true
    end

    [:obsolete_combination, :unavailable, :unavailable_misspelling].each do |status|
      it "keeps the spelling of its source when the subspecies has the status #{status}" do
        create_subspecies 'Atta melleus minor', status

        expect(script.species_part_of_subspecies_vs_species).to eq []
        expect(script.empty?).to eq true
      end
    end

    it "is reported for an obsolete combination when it is another epithet" do
      subspecies = create_subspecies 'Atta nigra minor', :obsolete_combination

      expect(script.species_part_of_subspecies_vs_species).to eq [subspecies]
    end
  end

  describe "the epithets of an infrasubspecies" do
    let(:subspecies) { create_subspecies 'Atta mellea fuscus', :valid }

    def create_infrasubspecies name_string
      create :infrasubspecies, :unavailable, name_string: name_string, subspecies: subspecies, species: species, genus: genus
    end

    it "are not reported for a different ending (always an unavailable name)" do
      create_infrasubspecies 'Atta melleus fusca jactans'

      expect(script.species_part_of_infrasubspecies_vs_subspecies).to eq []
      expect(script.subspecies_part_of_infrasubspecies_vs_subspecies).to eq []
      expect(script.empty?).to eq true
    end

    it "are reported when they are other epithets" do
      infrasubspecies = create_infrasubspecies 'Atta nigra minor jactans'

      expect(script.species_part_of_infrasubspecies_vs_subspecies).to eq [infrasubspecies]
      expect(script.subspecies_part_of_infrasubspecies_vs_subspecies).to eq [infrasubspecies]
    end
  end

  describe "the genus part" do
    it "is reported for an obsolete combination too" do
      subspecies = create_subspecies 'Eciton mellea minor', :obsolete_combination

      expect(script.genus_part_of_subspecies_vs_species).to eq [subspecies]
    end
  end

  describe "rendering" do
    before { create_subspecies 'Atta melleus minor', :synonym }

    it_behaves_like "a database script with renderable results"
  end
end
