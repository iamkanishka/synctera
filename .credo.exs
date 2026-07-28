%{
  configs: [
    %{
      name: "default",
      files: %{
        included: ["lib/", "test/", "mix.exs"],
        excluded: ["_build/", "deps/", "cover/", "doc/"]
      },
      strict: true,
      color: true,
      checks: [
  # Consistency
  {Credo.Check.Consistency.ExceptionNames},
  {Credo.Check.Consistency.LineEndings},
  {Credo.Check.Consistency.ParameterPatternMatching},
  {Credo.Check.Consistency.SpaceAroundOperators},
  {Credo.Check.Consistency.SpaceInParentheses},

  # Design
  {Credo.Check.Design.AliasUsage, false},
  {Credo.Check.Design.TagFIXME, exit_status: 0},
  {Credo.Check.Design.TagTODO, exit_status: 0},

  # Readability
  {Credo.Check.Readability.AliasOrder},
  {Credo.Check.Readability.FunctionNames},
  {Credo.Check.Readability.LargeNumbers},
  {Credo.Check.Readability.MaxLineLength, max_length: 100},
  {Credo.Check.Readability.ModuleAttributeNames},
  {Credo.Check.Readability.ModuleDoc},
  {Credo.Check.Readability.ModuleNames},
  {Credo.Check.Readability.ParenthesesInCondition},
  {Credo.Check.Readability.PredicateFunctionNames},
  {Credo.Check.Readability.SinglePipe, false},
  {Credo.Check.Readability.Specs, false},
  {Credo.Check.Readability.StringSigils},
  {Credo.Check.Readability.TrailingBlankLine},

  # Refactoring
  {Credo.Check.Refactor.ABCSize, max_size: 50},
  {Credo.Check.Refactor.CondStatements},
  {Credo.Check.Refactor.CyclomaticComplexity, max_complexity: 15},
  {Credo.Check.Refactor.DoubleBooleanNegation},
  {Credo.Check.Refactor.FunctionArity, max_arity: 12},
  {Credo.Check.Refactor.MapInto, false},
  {Credo.Check.Refactor.MatchInCondition},
  {Credo.Check.Refactor.NegatedConditionsInUnless},
  {Credo.Check.Refactor.Nesting, max_nesting: 4},
  {Credo.Check.Refactor.UnlessWithElse},
  {Credo.Check.Refactor.LongQuoteBlocks, false},

  # Warnings
  {Credo.Check.Warning.ApplicationConfigInModuleAttribute},
  {Credo.Check.Warning.BoolOperationOnSameValues},
  {Credo.Check.Warning.ExpensiveEmptyEnumCheck},
  {Credo.Check.Warning.IExPry},
  {Credo.Check.Warning.IoInspect},
  {Credo.Check.Warning.LazyLogging, false},
  {Credo.Check.Warning.MixEnv},
  {Credo.Check.Warning.OperationOnSameValues},
  {Credo.Check.Warning.RaiseInsideRescue},
  {Credo.Check.Warning.UnsafeExec},

  # Disabled
  {Credo.Check.Design.DuplicatedCode, false}
]
    }
  ]
}
