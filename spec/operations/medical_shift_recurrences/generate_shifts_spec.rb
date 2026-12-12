# frozen_string_literal: true

require "rails_helper"

RSpec.describe MedicalShiftRecurrences::GenerateShifts, type: :operation do
  describe ".result" do
    let(:user) { create(:user) }
    # Thursdays after 2026-09-01: 09-03, 09-10, 09-17, 09-24
    let(:target_date) { Date.new(2026, 9, 30) }
    let(:expected_dates) { [Date.new(2026, 9, 3), Date.new(2026, 9, 10), Date.new(2026, 9, 17), Date.new(2026, 9, 24)] }
    let(:recurrence) do
      create(
        :medical_shift_recurrence,
        user: user,
        frequency: "weekly",
        day_of_week: 4,
        start_date: Date.new(2026, 9, 1),
        last_generated_until: nil,
        color: "#ff5733",
        hospital_name: "Hospital Teste",
        amount_cents: 150_000
      )
    end

    def generate
      described_class.result(medical_shift_recurrence: recurrence, target_date: target_date)
    end

    it "creates a shift for each date up to target_date" do
      result = generate

      expect(result.created_shifts.map(&:start_date)).to eq(expected_dates)
    end

    it "copies the recurrence attributes, including color" do # rubocop:disable RSpec/MultipleExpectations
      result = generate

      result.created_shifts.each do |shift|
        expect(shift.color).to eq("#ff5733")
        expect(shift.hospital_name).to eq("Hospital Teste")
        expect(shift.amount_cents).to eq(150_000)
        expect(shift.user_id).to eq(user.id)
        expect(shift.medical_shift_recurrence_id).to eq(recurrence.id)
        expect(shift.paid).to be false
      end
    end

    it "sets last_generated_until to target_date" do
      generate

      expect(recurrence.reload.last_generated_until).to eq(target_date)
    end

    it "does not create duplicates when run again" do
      generate
      recurrence.update!(last_generated_until: nil)

      result = generate

      expect(result.created_shifts).to be_empty
      expect(result.skipped_dates).to eq(expected_dates)
      expect(recurrence.medical_shifts.count).to eq(4)
    end

    it "does not recreate a shift the user deleted" do
      generate
      recurrence.medical_shifts.find_by(start_date: Date.new(2026, 9, 10)).destroy
      recurrence.update!(last_generated_until: nil)

      result = generate

      expect(result.created_shifts).to be_empty
      expect(recurrence.medical_shifts.pluck(:start_date)).not_to include(Date.new(2026, 9, 10))
    end

    it "only fills the missing dates" do
      create(:medical_shift, user: user, medical_shift_recurrence: recurrence, start_date: Date.new(2026, 9, 17))

      result = generate

      expect(result.created_shifts.map(&:start_date)).to eq(expected_dates - [Date.new(2026, 9, 17)])
      expect(result.skipped_dates).to eq([Date.new(2026, 9, 17)])
    end

    it "sets last_generated_until to target_date when there are no dates to generate" do
      recurrence.update!(start_date: Date.new(2026, 12, 1))

      result = generate

      expect(result.created_shifts).to be_empty
      expect(recurrence.reload.last_generated_until).to eq(target_date)
    end

    it "locks the recurrence while generating" do
      expect(recurrence).to receive(:with_lock).and_call_original

      generate
    end

    it "does not move last_generated_until backwards" do
      recurrence.update!(last_generated_until: Date.new(2026, 12, 31))

      generate

      expect(recurrence.reload.last_generated_until).to eq(Date.new(2026, 12, 31))
    end

    context "when a shift cannot be created" do
      # Makes the 09-17 shift fail the model's color validation.
      before do
        allow(MedicalShifts::Create).to receive(:result).and_wrap_original do |original, attributes:, user_id:|
          attributes = attributes.merge(color: "invalid") if attributes[:start_date] == Date.new(2026, 9, 17)
          original.call(attributes:, user_id:)
        end
      end

      it "stops at the failed date" do
        result = generate

        expect(result.created_shifts.map(&:start_date)).to eq([Date.new(2026, 9, 3), Date.new(2026, 9, 10)])
        expect(result.failed_date).to eq(Date.new(2026, 9, 17))
      end

      it "sets last_generated_until to the day before the failed date" do
        generate

        expect(recurrence.reload.last_generated_until).to eq(Date.new(2026, 9, 16))
      end

      it "is still successful" do
        expect(generate).to be_success
      end
    end
  end
end
