//! 验证 M0 Rust Crate 的构建身份。

#[test]
fn reports_m0_build_identity() {
    assert_eq!(nebula_core::PROJECT_NAME, "NebulaKV");
    assert_eq!(nebula_core::MILESTONE, "M0");
}
