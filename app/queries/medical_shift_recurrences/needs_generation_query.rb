# frozen_string_literal: true

module MedicalShiftRecurrences
  # last_generated_until means "every occurrence up to this date was handled"
  # (see MedicalShiftRecurrences::GenerateShifts), not "date of the last
  # generated shift".
  class NeedsGenerationQuery < ApplicationQuery
    attr_reader :target_date, :relation

    def initialize(target_date:, relation: MedicalShiftRecurrence)
      @target_date = target_date
      @relation = relation
    end

    def call
      relation
        .active
        .where(
          "last_generated_until IS NULL OR last_generated_until < ?",
          target_date
        )
    end
  end
end
