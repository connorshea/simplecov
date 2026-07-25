# frozen_string_literal: true

module SimpleCov
  class SourceFile
    # Builds the `CoverageStatistics` triple (`:line`, `:branch`, `:method`)
    # for a SourceFile, regardless of which criteria were actually enabled
    # during the run — disabled or empty criteria collapse to 0/0/0 so
    # downstream consumers don't have to special-case enable-state.
    class Statistics
      def initialize(source_file)
        @source_file = source_file
      end

      # Each criterion contributes a single CoverageStatistics, so they
      # are written straight into the result hash rather than each
      # building a one-entry hash to be splatted into it.
      def call
        {
          line: line_statistics,
          branch: branch_statistics,
          method: method_statistics
        }
      end

    private

      def line_statistics
        sf = @source_file
        CoverageStatistics.new(
          total_strength: sf.lines.sum { |line| line.coverage.to_i },
          covered: sf.covered_lines.size,
          missed: sf.missed_lines.size,
          omitted: sf.never_lines.size
        )
      end

      def branch_statistics
        sf = @source_file
        # Files added via track_files but never loaded/required have no
        # branch data. Report 0% instead of misleading 100% (see #902).
        if sf.not_loaded? && sf.covered_branches.empty? && sf.missed_branches.empty?
          return CoverageStatistics.new(covered: 0, missed: 0, percent: 0.0)
        end

        CoverageStatistics.new(covered: sf.covered_branches.size, missed: sf.missed_branches.size)
      end

      def method_statistics
        sf = @source_file
        if sf.not_loaded? && sf.covered_methods.empty? && sf.missed_methods.empty?
          return CoverageStatistics.new(covered: 0, missed: 0, percent: 0.0)
        end

        CoverageStatistics.new(covered: sf.covered_methods.size, missed: sf.missed_methods.size)
      end
    end
  end
end
