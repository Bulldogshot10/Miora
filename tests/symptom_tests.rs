use miora::domain::symptom::SymptomCode;
use miora::engine::symptom_model::{SymptomObservation, probability_on_cycle_day};

#[test]
fn symptom_codes_have_stable_storage_keys() {
    assert_eq!(SymptomCode::Cramps.as_str(), "cramps");
    assert_eq!(
        SymptomCode::parse_key("bloating"),
        Some(SymptomCode::Bloating)
    );
    assert_eq!(SymptomCode::parse_key("unknown"), None);
}

#[test]
fn symptom_probability_partially_pools_sparse_cycle_day_observations() {
    let history = [
        SymptomObservation {
            cycle_day: 22,
            occurred: true,
        },
        SymptomObservation {
            cycle_day: 22,
            occurred: false,
        },
        SymptomObservation {
            cycle_day: 22,
            occurred: true,
        },
        SymptomObservation {
            cycle_day: 23,
            occurred: true,
        },
    ];

    let probability = probability_on_cycle_day(&history, 22).unwrap();
    assert!((0.62..0.64).contains(&probability));
}

#[test]
fn symptom_probability_is_unknown_without_observations() {
    assert!(probability_on_cycle_day(&[], 22).is_none());
}

#[test]
fn symptom_probability_is_not_reported_when_target_day_has_no_symptoms() {
    let history = [
        SymptomObservation {
            cycle_day: 22,
            occurred: false,
        },
        SymptomObservation {
            cycle_day: 23,
            occurred: true,
        },
    ];

    assert!(probability_on_cycle_day(&history, 22).is_none());
}
