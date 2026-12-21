# frozen_string_literal: true

require 'rails_helper'

describe DatabaseScripts::ReferencesWithDisagreeingYearAndDate do
  let(:script) { described_class.new }

  context "with results" do
    let!(:reference) { create :any_reference, year: 2025, date: '20240410' }

    specify { expect(script.results).to eq [reference] }

    it_behaves_like "a database script with renderable results"
  end

  it "does not report a date in the year, or no date" do
    create :any_reference, year: 2025, date: '20250410'
    create :any_reference, year: 2025, date: nil

    expect(script.results).to eq []
  end

  context "when the reference is online early" do
    it "does not report a date in the stated (printed) year" do
      create :any_reference, year: 2022, stated_year: '2023', date: '202312', online_early: true

      expect(script.results).to eq []
    end

    it "reports a date in neither year, and a date in a later year without a stated year" do
      other_year = create :any_reference, year: 2022, stated_year: '2023', date: '202412', online_early: true
      no_stated_year = create :any_reference, year: 2022, stated_year: nil, date: '202312', online_early: true

      expect(script.results).to contain_exactly(other_year, no_stated_year)
    end
  end

  it "reports a date in the stated year when the reference is not online early" do
    reference = create :any_reference, year: 2020, stated_year: '2021', date: '20210207', online_early: false

    expect(script.results).to eq [reference]
  end
end
