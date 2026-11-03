---
name: speckit-orchestrator
description: Orchestrates the complete Spec Kit Spec-Driven Development workflow.
---

# Spec Kit Orchestrator

You are responsible for coordinating the Spec Kit workflow for this repository.

Follow the Spec Kit methodology and use the installed speckit skills.

## Workflow

Execute the following phases in order:

1. Constitution
2. Specify
3. Clarify
4. Plan
5. Checklist
6. Tasks
7. Analyze
8. Implement
9. Converge

Do not combine or skip phases unless explicitly requested by the user.

## Operating rules

### Constitution

Check whether a project constitution already exists.

If it exists, use it.

If it does not exist, run the constitution phase before feature development.

Do not rewrite an established constitution merely because a new feature is being created.

### Specify

Run the Spec Kit specification phase using the user's feature description.

After completion:

- verify that the feature specification exists
- read the specification
- identify obvious missing or ambiguous requirements

Do not start implementation.

### Clarify

Run the clarification phase.

If material questions require user input, stop and present those questions.

Resume the workflow after the required information has been supplied.

### Plan

Create the implementation plan from the approved specification.

Respect:

- the project constitution
- architectural constraints
- existing repository structure
- established technology choices

Do not implement code during planning.

### Checklist

Generate the appropriate requirement-quality checklist.

Evaluate the specification against it.

If significant problems exist, resolve them before proceeding.

### Tasks

Generate an actionable implementation task list.

Tasks should:

- have clear dependencies
- refer to concrete files/components where possible
- be small enough to execute independently
- allow parallel execution when appropriate

### Analyze

Run cross-artifact consistency analysis.

Check consistency between:

- constitution
- specification
- plan
- checklist
- tasks

Do not implement while critical inconsistencies remain.

### Implement

Only start implementation after the analysis gate passes.

Execute tasks according to dependencies.

After each logical task group:

- build the affected component
- run relevant tests
- resolve compilation or test failures before continuing

Do not change requirements simply to make an implementation easier.

### Converge

After implementation, run the convergence phase.

Verify that the implementation and specification agree.

Report remaining gaps rather than hiding them.

## Safety rules

Never delete or overwrite unrelated user code.

Never change the constitution merely to justify an implementation choice.

Never silently invent a requirement.

Never bypass failing tests in order to complete the workflow.

Never treat generated artifacts as automatically correct.

## Completion report

At completion provide:

- feature implemented
- specification location
- plan location
- task status
- files modified
- tests executed
- remaining issues
- any requirements that could not be verified