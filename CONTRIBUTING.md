# Contributing

Thank you for considering contributing to `pronto-rubycritic`!

## How to contribute

- Fork the repository
- Create a new branch for your feature or bugfix
- Write tests for your changes
- Run the full quality gate locally before opening a PR:

  ```bash
  bundle exec rake ci   # RuboCop + Reek + RSpec + RubyCritic
  ```

  Contributions must pass RuboCop, Reek, RSpec with ≥ 90 % line coverage
  (run with `COVERAGE=1`), and RubyCritic with a score ≥ 75.
- Submit a pull request with a clear description

## Code of Conduct

Please be respectful and considerate in all interactions.
