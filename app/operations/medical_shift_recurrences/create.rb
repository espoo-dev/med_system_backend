# frozen_string_literal: true

module MedicalShiftRecurrences
  class Create < Actor
    input :attributes, type: Hash
    input :user_id, type: Integer

    output :medical_shift_recurrence, type: MedicalShiftRecurrence
    output :shifts_created, type: Array, default: -> { [] }

    GENERATION_HORIZON_MONTHS = 2

    def call
      create_recurrence
      generation = generate_shifts
      log_success(generation.failed_date)
    end

    private

    def create_recurrence
      self.medical_shift_recurrence = MedicalShiftRecurrence.new(
        attributes.reverse_merge(user_id: user_id)
      )

      return if medical_shift_recurrence.save

      log_error(medical_shift_recurrence.errors.full_messages)
      fail!(error: medical_shift_recurrence.errors.full_messages)
    end

    def generate_shifts
      generation = GenerateShifts.result(
        medical_shift_recurrence:,
        target_date: GENERATION_HORIZON_MONTHS.months.from_now.to_date
      )
      self.shifts_created = generation.created_shifts
      generation
    end

    def log_success(failed_date)
      Rails.logger.info(
        "MedicalShiftRecurrences::Create succeeded " \
        "recurrence_id=#{medical_shift_recurrence.id} user_id=#{user_id} " \
        "shifts_created_count=#{shifts_created.count} shifts_created_ids=#{shifts_created.map(&:id)} " \
        "failed_date=#{failed_date}"
      )
    end

    def log_error(errors)
      Rails.logger.error(
        "MedicalShiftRecurrences::Create failed " \
        "user_id=#{user_id} errors=#{errors.join(', ')}"
      )
    end
  end
end
