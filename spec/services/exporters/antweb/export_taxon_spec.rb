# frozen_string_literal: true

require 'rails_helper'

describe Exporters::Antweb::ExportTaxon do
  include TestLinksHelpers

  describe "HEADER" do
    it "is the same as the code" do
      expected = "antcat id\t" \
        "subfamily\t" \
        "tribe\t" \
        "genus\t" \
        "subgenus\t" \
        "species\t" \
        "subspecies\t" \
        "author date\t" \
        "author date html\t" \
        "authors\t" \
        "year\t" \
        "status\t" \
        "available\t" \
        "current valid name\t" \
        "original combination\t" \
        "was original combination\t" \
        "fossil\t" \
        "taxonomic history html\t" \
        "reference id\t" \
        "bioregion\t" \
        "country\t" \
        "current valid rank\t" \
        "hol id\t" \
        "current valid parent\t" \
        "homonym replaced by\t" \
        "status act html"
      expect(described_class::HEADER).to eq expected
    end
  end

  describe "#call" do
    describe "values containing tabs or newlines" do
      let(:protonym) { create :protonym, :species_group }
      let(:taxon) { create :species, protonym: protonym }

      before do
        protonym.update_columns(locality: "Costa\tRica\nSouth") # Skip attribute stripping.
      end

      it "keeps one row with the right number of columns" do
        row = described_class[taxon]

        expect(row).not_to include "\n"
        expect(row.split("\t", -1).size).to eq described_class::HEADER.split("\t").size
        expect(row.split("\t", -1)[20]).to eq "Costa RicaSouth"
      end
    end

    describe "exporting a subspecies`" do
      let(:taxon) { create :subspecies }

      specify do
        taxon_attributes = Exporters::Antweb::TaxonAttributes[taxon]
        results = described_class[taxon].split("\t", -1)

        expect(results[0]).to eq taxon_attributes[:antcat_id].to_s
        expect(results[1]).to eq taxon_attributes[:subfamily].to_s
        expect(results[2]).to eq taxon_attributes[:tribe].to_s
        expect(results[3]).to eq taxon_attributes[:genus].to_s
        expect(results[4]).to eq taxon_attributes[:subgenus].to_s
        expect(results[5]).to eq taxon_attributes[:species].to_s
        expect(results[6]).to eq taxon_attributes[:subspecies].to_s
        expect(results[7]).to eq taxon_attributes[:author_date].to_s
        expect(results[8]).to eq taxon_attributes[:author_date_html].to_s
        expect(results[9]).to eq taxon_attributes[:authors].to_s
        expect(results[11]).to eq taxon_attributes[:status].to_s
        expect(results[12]).to eq({ true => 'TRUE', false => 'FALSE' }[taxon_attributes[:available]])
        expect(results[13]).to eq taxon_attributes[:current_valid_name].to_s
        expect(results[14]).to eq({ true => 'TRUE', false => 'FALSE' }[taxon_attributes[:original_combination]])
        expect(results[15]).to eq taxon_attributes[:was_original_combination].to_s
        expect(results[16]).to eq({ true => 'TRUE', false => 'FALSE' }[taxon_attributes[:fossil]])
        expect(results[17]).to eq taxon_attributes[:taxonomic_history_html].to_s
        expect(results[18]).to eq taxon_attributes[:reference_id].to_s
        expect(results[19]).to eq taxon_attributes[:bioregion].to_s
        expect(results[20]).to eq taxon_attributes[:country].to_s
        expect(results[21]).to eq taxon_attributes[:current_valid_rank].to_s
        expect(results[22]).to eq taxon_attributes[:hol_id].to_s
        expect(results[23]).to eq taxon_attributes[:current_valid_parent].to_s
        expect(results[24]).to eq taxon_attributes[:homonym_replaced_by].to_s
        expect(results[25]).to eq taxon_attributes[:status_act_html].to_s
      end
    end
  end
end
