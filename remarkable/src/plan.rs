use crate::state::State;

pub struct Synced {
    pub paper_id: i64,
    pub has_pdf: bool,
}

/// A paper already on the device keeps its PDF even when the library's is replaced, as its
/// annotations were made on that one.
pub fn absorb(state: &mut State, revision: i64, papers: &[Synced], removed: &[i64]) {
    for paper in papers {
        let id = paper.paper_id;
        state.removed.remove(&id);
        if !paper.has_pdf {
            state.wanted.remove(&id);
        } else if !state.docs.contains_key(&id)
            && !state.pending.contains_key(&id)
            && !state.dismissed.contains(&id)
        {
            state.wanted.insert(id);
        }
    }
    for &id in removed {
        state.wanted.remove(&id);
        state.pending.remove(&id);
        if state.docs.contains_key(&id) {
            state.removed.insert(id);
        }
    }
    state.revision = revision;
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::state::{Doc, Pending};

    fn doc(uuid: &str) -> Doc {
        Doc {
            uuid: uuid.into(),
            pdf_sha256: "a".into(),
            uploaded: None,
        }
    }

    #[test]
    fn fetches_only_papers_with_a_pdf_that_the_device_lacks_and_wasnt_told_to_forget() {
        let mut state = State::default();
        state.docs.insert(1, doc("one"));
        state.pending.insert(
            2,
            Pending {
                name: "Two".into(),
                pdf_sha256: "b".into(),
            },
        );
        state.dismissed.insert(3);
        let papers: Vec<Synced> = [(1, true), (2, true), (3, true), (4, true), (5, false)]
            .into_iter()
            .map(|(paper_id, has_pdf)| Synced { paper_id, has_pdf })
            .collect();
        absorb(&mut state, 9, &papers, &[]);
        assert_eq!(state.wanted.iter().copied().collect::<Vec<_>>(), vec![4]);
        assert_eq!(state.revision, 9);
    }

    #[test]
    fn takes_papers_that_left_the_library_off_the_device_or_out_of_the_queue() {
        let mut state = State::default();
        state.docs.insert(1, doc("one"));
        state.pending.insert(
            2,
            Pending {
                name: "Two".into(),
                pdf_sha256: "b".into(),
            },
        );
        state.wanted.insert(4);
        absorb(&mut state, 2, &[], &[1, 2, 3, 4]);
        assert!(state.removed.contains(&1) && !state.removed.contains(&3));
        assert!(state.pending.is_empty() && state.wanted.is_empty());
    }

    #[test]
    fn keeps_a_paper_that_came_back_before_it_was_taken_off() {
        let mut state = State::default();
        state.docs.insert(1, doc("one"));
        absorb(&mut state, 2, &[], &[1]);
        absorb(
            &mut state,
            3,
            &[Synced {
                paper_id: 1,
                has_pdf: true,
            }],
            &[],
        );
        assert!(state.removed.is_empty());
    }
}
