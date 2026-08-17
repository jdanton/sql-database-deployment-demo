# 9. Adoption plan

A staged rollout. Each phase delivers something useful on its own and is safe to
sit in for a while — this does not require a big-bang cutover, and it should not
be attempted as one.

The sequencing principle: **measure, then describe, then automate the safe
direction, then automate production.** Most failed adoptions invert this and
start by automating production deployment, which is the step with the least
slack for being wrong.

---

## Phase 0 — Baseline and measure (weeks 1–2)

**Goal:** know what you actually have. Change nothing.

- [ ] Pick **one** database. Not the most critical, not the most trivial — one
      with real change traffic.
- [ ] Extract it into an SDK-style project ([02](02-getting-started.md)).
- [ ] Get it building. Work the warning list down; each item is a real finding.
- [ ] Prove the baseline: deploy report against **prod** must show **no changes**.
- [ ] Commit the baseline on its own.
- [ ] Run a deploy report against test and dev. **Keep the output.**
- [ ] Turn on `drift-check.yml`, `failOnDrift: false`.

**Deliverable:** a measurement of how far apart your environments are. This is
the most persuasive artifact in the whole exercise — and nobody has it today.

**Do not** deploy anything from the project yet.

**Risk if skipped:** you automate deployment onto environments whose actual state
nobody has verified, and the first automated publish is also the first time
anyone finds out.

---

## Phase 1 — Read-only in the pipeline (weeks 3–4)

**Goal:** the team sees deployment plans on every change, without any deployment.

- [ ] Register `azure-pipelines.yml`; run only `build` and `validate`.
- [ ] Branch policy on `main`: PR required, build must pass, one reviewer.
- [ ] Every schema change now goes through a PR **in addition to** the current
      manual deployment. Yes, this is duplicated effort. It is short, and it is
      how the team learns to read a plan before the plan matters.
- [ ] Work the drift backlog: back-port hand-made changes into the project until
      the nightly check is quiet.

**Deliverable:** every database change reviewed as a diff plus a generated plan.
Deployment is still manual.

**Exit criterion:** the drift check has been clean for a week, and the team can
read a deploy report without help.

---

## Phase 2 — Automate dev (weeks 5–6)

**Goal:** stop deploying dev by hand.

- [ ] Enable the `deploy_dev` stage.
- [ ] Rule: **dev is changed only by merging a PR.** No SSMS.
- [ ] Give each developer a personal database ([03](03-developer-workflow.md)).
- [ ] Move reference data into the post-deploy script ([06](06-reference-data-and-scripts.md)).

**Deliverable:** dev deploys automatically. Test and prod unchanged.

**Exit criterion:** two weeks of dev deployments with no manual intervention,
and the dev drift check stays clean.

The rule is the hard part, not the tooling. The first time someone fixes dev in
SSMS "just quickly", the drift check will catch it — treat that as the process
working, not as someone failing.

---

## Phase 3 — Automate test, with approval (weeks 7–9)

**Goal:** promotion instead of re-authoring.

- [ ] Enable `deploy_test`; add approvers to the `sqldb-test` Environment.
- [ ] Confirm the same artifact built for dev is what deploys to test.
- [ ] Practise the awkward cases **here**, deliberately, while it is cheap:
      an undeclared rename, a `NOT NULL` change, an expand/contract.
- [ ] Write down which changes need a maintenance window.

**Deliverable:** test deploys on approval from the same artifact as dev.

**Exit criterion:** the team has executed at least one expand/contract end to
end, and the data-loss gate has fired at least once on a real change and been
handled correctly.

That second criterion matters more than it looks. A team that has never seen the
gate fire does not yet know what to do when it fires in front of production.

---

## Phase 4 — Automate production (weeks 10–12)

**Goal:** production deploys through the pipeline.

- [ ] Enable `deploy_prod`; add approvers to `sqldb-prod`.
- [ ] Confirm the four independent protections ([04](04-pipeline-design.md)).
- [ ] Agree the release window and the point-of-no-return.
- [ ] Rehearse recovery: restore a prod copy, deploy to it, time it.
- [ ] First production deployment: pick a trivial, additive change. The point is
      to exercise the pipeline, not the change.
- [ ] `failOnDrift: true` on the drift check.

**Deliverable:** production deploys through the pipeline with approval.

**Exit criterion:** three consecutive production releases with no manual step.

---

## Phase 5 — Consolidate (ongoing)

- [ ] Onboard the remaining databases, in decreasing order of change traffic.
- [ ] `TreatTSqlWarningsAsErrors=true` once the warning backlog is zero.
- [ ] Consider `DropObjectsNotInSource=True` — only after sustained clean drift
      checks, and understand what it turns on ([07](07-publish-profiles.md)).
- [ ] Add a post-deploy smoke check that connects as the application identity and
      executes one representative procedure. This catches the permission failures
      that schema deployment alone does not.
- [ ] Prune accumulated pre/post-deploy blocks.

---

## What will go wrong

**"The extract does not compile."** Expected. Those are pre-existing defects the
compiler found. Budget real time for it in Phase 0 — it is the single most
underestimated task here.

**"Someone changed prod directly."** They will, especially during an incident.
The process is not "never" — it is "back-port it the same day." The drift check
exists to make sure that happens.

**"The generated script is worse than what we would write."** Sometimes true, on
large tables. That is what the review step is for, and
[05](05-safe-schema-changes.md) covers the hand-written escape hatch.

**"This is slower than what we do now."** For a single small change, it is. The
comparison that matters is against the *release* — including the coordination,
the drift discovery, and the incidents caused by environments nobody could
describe.

**Enthusiasm collapses in Phase 1**, because it is duplicated effort with no
payoff yet. Keep it short, and keep showing the drift numbers.

---

## What to measure

Worth tracking, because they make the case better than any argument:

- **Drift findings per environment per week** — should trend to zero.
- **Failed deployments** — should trend to zero, and each failure should be
  caught in dev or test rather than prod.
- **Lead time from merge to production.**
- **Deployments requiring manual intervention** — the number that should reach
  zero and stay there.
- **Data-loss gate firings** — *not* a failure metric. Each one is an incident
  that did not happen.

---

Back to the [README](../README.md).
