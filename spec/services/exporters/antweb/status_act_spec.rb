# frozen_string_literal: true

require 'rails_helper'

describe "Exporters::Antweb::StatusAct" do
  subject(:result) { Exporters::Antweb::StatusAct[taxon] }

  let(:text) { ActionController::Base.helpers.strip_tags(result.html) }

  def reference_of year, author = 'Bolton, B.', **attributes
    create :article_reference, author_string: author, year: year, **attributes
  end

  def add_item owner, trait, year, author = 'Bolton, B.', reference: nil, **attributes
    create :history_item, trait, protonym: owner.protonym, reference: reference || reference_of(year, author),
      **attributes
  end

  def species_named name, *traits, genus: nil, **attributes
    genus ||= create :genus, name_string: name.split.first
    create :species, *traits, name_string: name, genus: genus, **attributes
  end

  describe "a synonym of species-group rank" do
    let(:senior) { create :species }
    let(:other_senior) { create :species }
    let(:taxon) { create :species, :synonym, current_taxon: senior }

    def synonymized year, author = 'Bolton, B.', senior_name: senior, **attributes
      add_item taxon, :junior_synonym_of, year, author, object_protonym: senior_name.protonym, **attributes
    end

    it "gives the earliest citation, linked" do
      synonymized 2011, 'Heterick, B. E.', pages: '40'
      synonymized 2012

      expect(text).to eq 'Synonymized by Heterick, 2011: 40'
      expect(result.html).to include '/references/'
      expect(result.reason).to eq nil
    end

    it "is about the last synonymy when the name was synonymized, revived and synonymized again" do
      synonymized 1922, 'Wheeler, W. M.'
      add_item taxon, :status_as_species, 1950, 'Creighton, W. S.'
      synonymized 1995, pages: '7'

      expect(text).to eq 'Synonymized by Bolton, 1995: 7'
    end

    it "does not take an earlier synonymy under another name" do
      synonymized 2000, 'Mackay, W.', senior_name: other_senior
      synonymized 2010, 'Mackay, W.', pages: '199'

      expect(text).to eq 'Synonymized by Mackay, 2010: 199'
    end

    it "is empty when a later line says something else" do
      synonymized 1995
      add_item taxon, :status_as_species, 2005

      expect(result).to have_attributes html: nil, reason: Exporters::Antweb::StatusAct::LATER_LINE
    end

    it "is empty when a line of the same year says something else" do
      synonymized 1995
      add_item taxon, :subspecies_of, 1995, 'Radchenko, A. G.', object_protonym: other_senior.protonym

      expect(result).to have_attributes html: nil, reason: Exporters::Antweb::StatusAct::SAME_TIME_AS_OTHER
    end

    it "is empty when two papers of the first year have it" do
      synonymized 1995
      synonymized 1995, 'Radchenko, A. G.'

      expect(result).to have_attributes html: nil, reason: Exporters::Antweb::StatusAct::SEVERAL_FIRST
    end

    it "uses the full dates of two papers of one year" do
      synonymized 1995, reference: reference_of(1995, date: '19951001')
      synonymized 1995, reference: reference_of(1995, 'Radchenko, A. G.', date: '1995-03-01'), pages: '3'

      expect(text).to eq 'Synonymized by Radchenko, 1995: 3'
    end

    it "takes the first page of one paper that is cited twice" do
      reference = reference_of 1995
      synonymized 1995, reference: reference, pages: '3'
      synonymized 1995, reference: reference, pages: '9'

      expect(text).to eq 'Synonymized by Bolton, 1995: 3'
    end

    it "is empty when the citation has a note" do
      synonymized 1995, citation_note: '[provisional]'

      expect(result).to have_attributes html: nil, reason: Exporters::Antweb::StatusAct::CITATION_NOTE
    end

    it "is empty when a freeform line is about its status" do
      synonymized 1995
      create :history_item, :taxt, protonym: taxon.protonym, taxt: 'Revived from synonymy: Smith, 2001.'

      expect(result).to have_attributes html: nil, reason: Exporters::Antweb::StatusAct::FREEFORM_LINE
    end

    it "is empty when AntCat has no such line" do
      expect(result).to have_attributes html: nil, reason: Exporters::Antweb::StatusAct::NO_LINE
    end
  end

  describe "a synonym of genus rank" do
    let(:senior) { create :genus }
    let(:taxon) { create :genus, :synonym, current_taxon: senior }

    it "reads the lines of genus-group names" do
      add_item taxon, :as_genus, 1910
      add_item taxon, :as_synonym_of, 1922, object_taxon: senior, pages: '5'
      expect(text).to eq 'Synonymized by Bolton, 1922: 5'
    end

    it "does not read a line as senior synonym" do
      add_item taxon, :as_synonym_of, 1922, object_taxon: senior, subtype: 'Senior'
      expect(result).to have_attributes html: nil, reason: Exporters::Antweb::StatusAct::NO_LINE
    end
  end

  describe "an old combination" do
    let(:genus) { create :genus, name_string: 'Lasius' }
    let(:protonym) { create :protonym, :species_group }
    let(:other_genus) { create :genus, name_string: 'Formica' }

    context "when the name is now in another genus" do
      let(:current) { species_named 'Lasius niger', genus: genus, protonym: protonym }
      let(:taxon) do
        species_named 'Formica nigra', genus: other_genus, protonym: protonym, status: Status::OBSOLETE_COMBINATION,
          current_taxon: current
      end

      it "gives the combination, from the history of the current name" do
        add_item current, :combination_in, 1861, 'Mayr, G.', object_taxon: genus, pages: '49'
        add_item current, :combination_in, 1903, object_taxon: genus

        expect(text).to eq 'Combined in Lasius by Mayr, 1861: 49'
      end

      it "gives the return to the genus when the name left it between" do
        add_item current, :combination_in, 1861, 'Mayr, G.', object_taxon: genus
        add_item current, :combination_in, 1900, object_taxon: other_genus
        add_item current, :combination_in, 1950, object_taxon: genus, pages: '2'

        expect(text).to eq 'Combined in Lasius by Bolton, 1950: 2'
      end

      it "counts a subgenus of the genus" do
        subgenus = create :subgenus, genus: genus, name_string: 'Lasius (Acanthomyops)'
        add_item current, :combination_in, 1861, 'Mayr, G.', object_taxon: subgenus, pages: '49'

        expect(text).to eq 'Combined in Lasius by Mayr, 1861: 49'
      end
    end

    context "when a subspecies is now a species" do
      let(:current) { species_named 'Lasius brunneus', genus: genus, protonym: protonym }
      let(:old_genus) { genus }
      let(:taxon) do
        create :subspecies, name_string: "#{old_genus.name.name} niger brunneus", genus: old_genus,
          species: create(:species, genus: old_genus), protonym: protonym, status: Status::OBSOLETE_COMBINATION,
          current_taxon: current
      end

      before do
        add_item current, :subspecies_of, 1893, object_protonym: create(:species).protonym
        add_item current, :status_as_species, 2011, 'Heterick, B. E.', pages: '54'
      end

      it "gives the act that raised it" do
        expect(text).to eq 'Raised to species by Heterick, 2011: 54'
      end

      context "with another genus as well" do
        let(:old_genus) { other_genus }

        it "gives both acts, in date order" do
          add_item current, :combination_in, 2015, object_taxon: genus, pages: '1'
          expect(text).to eq 'Raised to species by Heterick, 2011: 54; combined in Lasius by Bolton, 2015: 1'
        end

        it "gives both and says so when the order within a year is not known" do
          add_item current, :combination_in, 2011, object_taxon: genus, pages: '1'
          expect(text).to eq 'Combined in Lasius by Bolton, 2011: 1; raised to species by Heterick, 2011: 54'
          expect(result.reason).to eq Exporters::Antweb::StatusAct::ORDER_NOT_KNOWN
        end

        it "gives the one act that has a line, and says so" do
          expect(text).to eq 'Raised to species by Heterick, 2011: 54'
          expect(result.reason).to eq Exporters::Antweb::StatusAct::ONE_OF_TWO
        end

        it "is empty when the other act has lines that do not settle it" do
          add_item current, :combination_in, 1900, object_taxon: genus
          add_item current, :combination_in, 1950, object_taxon: other_genus

          expect(result).to have_attributes html: nil, reason: Exporters::Antweb::StatusAct::LATER_LINE
        end
      end
    end

    context "when a species is now a subspecies" do
      let(:species) { species_named 'Lasius niger', genus: genus }
      let(:current) do
        create :subspecies, name_string: 'Lasius niger brunneus', genus: genus, species: species, protonym: protonym
      end
      let(:taxon) do
        species_named 'Lasius brunneus', genus: genus, protonym: protonym, status: Status::OBSOLETE_COMBINATION,
          current_taxon: current
      end

      it "names the species" do
        add_item current, :subspecies_of, 1893, 'Forel, A.', object_protonym: species.protonym, pages: '3'
        expect(text).to eq 'Made a subspecies of Lasius niger by Forel, 1893: 3'
      end
    end

    context "when the current name is a synonym" do
      let(:senior) { create :species }
      let(:current) { create :species, :synonym, protonym: protonym, current_taxon: senior }
      let(:taxon) { create :species, :obsolete_combination, protonym: protonym, current_taxon: current }

      it "gives the synonymy" do
        add_item current, :junior_synonym_of, 1995, object_protonym: senior.protonym, pages: '7'
        expect(text).to eq 'Synonymized by Bolton, 1995: 7'
      end
    end

    context "when the current name is unidentifiable" do
      let(:current) { species_named 'Lasius luteus', :unidentifiable, genus: genus, protonym: protonym }
      let(:taxon) { create :species, :obsolete_combination, protonym: protonym, current_taxon: current }

      it "says so, with the genus" do
        add_item current, :incertae_sedis_in, 2011, 'Heterick, B. E.', object_taxon: genus, pages: '165'
        expect(text).to eq 'Unidentifiable, incertae sedis in Lasius: Heterick, 2011: 165'
      end

      it "is empty when the line is for another genus" do
        add_item current, :incertae_sedis_in, 2011, object_taxon: other_genus
        expect(result).to have_attributes html: nil, reason: Exporters::Antweb::StatusAct::OTHER_GENUS
      end
    end

    context "when only the spelling differs" do
      let(:current) { species_named 'Lasius niger', genus: genus, protonym: protonym }
      let(:taxon) do
        species_named 'Lasius nigra', genus: genus, protonym: protonym, status: Status::OBSOLETE_COMBINATION,
          current_taxon: current
      end

      specify { expect(result).to have_attributes html: nil, reason: Exporters::Antweb::StatusAct::SAME_GENUS_AND_RANK }
    end

    it "is empty when the current name has another protonym" do
      taxon = create :species, :obsolete_combination, current_taxon: create(:species)
      expect(Exporters::Antweb::StatusAct[taxon]).to have_attributes html: nil, reason: Exporters::Antweb::StatusAct::OTHER_PROTONYM
    end
  end

  describe "an old combination of genus-group rank" do
    let(:protonym) { create :protonym, :genus_group }
    let(:taxon) { create :subgenus, :obsolete_combination, protonym: protonym, current_taxon: create(:genus, protonym: protonym) }

    specify { expect(result).to have_attributes html: nil, reason: Exporters::Antweb::StatusAct::NOT_COVERED }
  end

  describe "a replaced homonym" do
    let(:replacement) { species_named 'Lasius novus' }
    let(:taxon) { create :species, :homonym, homonym_replaced_by: replacement }

    it "gives the replacement name and the citation" do
      add_item taxon, :homonym_replaced_by, 1995, object_taxon: replacement, pages: '7'
      expect(text).to eq 'Replaced by Lasius novus: Bolton, 1995: 7'
    end

    it "is empty when the line has no citation" do
      create :history_item, :homonym_replaced_by, protonym: taxon.protonym, object_taxon: replacement
      expect(result).to have_attributes html: nil, reason: Exporters::Antweb::StatusAct::NO_CITATION
    end
  end

  describe "odd records" do
    let(:taxon) { create :species, :synonym, current_taxon: create(:species) }

    it "leaves the cell empty and logs the record instead of stopping the export" do
      allow(taxon).to receive(:history_items_for_taxon).and_raise(NoMethodError, 'odd record')
      allow(Rails.logger).to receive(:error)

      expect(result).to have_attributes html: nil, reason: 'error: NoMethodError'
      expect(Rails.logger).to have_received(:error).with(/taxon #{taxon.id}: NoMethodError: odd record/)
    end
  end

  describe "other statuses" do
    [:valid, :unidentifiable, :unavailable].each do |status|
      it "is empty for #{status}" do
        taxon = create :species, status: status.to_s
        add_item taxon, :status_as_species, 1995

        expect(Exporters::Antweb::StatusAct[taxon]).to have_attributes html: nil, reason: Exporters::Antweb::StatusAct::NOT_COVERED
      end
    end
  end
end
