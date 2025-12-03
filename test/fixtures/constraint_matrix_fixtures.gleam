import dream_rangefinder/constraint_matrix.{
  type Bottleneck, type ConstraintMatrix, Bottleneck, ConstraintMatrix,
}
import dream_rangefinder/version.{type Version}
import gleam/option.{type Option, None}

pub fn empty_matrix() -> ConstraintMatrix {
  ConstraintMatrix(packages: [], shared_dependencies: [], bottlenecks: [])
}

pub fn bottleneck(
  dependency_name: String,
  minimum_version: Version,
  forced_by: List(String),
) -> Bottleneck {
  Bottleneck(
    dependency_name: dependency_name,
    minimum_version: minimum_version,
    forced_by: forced_by,
    could_be_lowered_to: None,
    if_you_loosen: [],
  )
}

pub fn bottleneck_with_what_if(
  dependency_name: String,
  minimum_version: Version,
  forced_by: List(String),
  could_be_lowered_to: Option(Version),
  if_you_loosen: List(String),
) -> Bottleneck {
  Bottleneck(
    dependency_name: dependency_name,
    minimum_version: minimum_version,
    forced_by: forced_by,
    could_be_lowered_to: could_be_lowered_to,
    if_you_loosen: if_you_loosen,
  )
}

pub fn matrix_with_bottlenecks(bottlenecks: List(Bottleneck)) -> ConstraintMatrix {
  ConstraintMatrix(
    packages: [],
    shared_dependencies: [],
    bottlenecks: bottlenecks,
  )
}

