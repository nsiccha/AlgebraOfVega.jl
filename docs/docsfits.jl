# DocsFits at the commit whose lint (lint.jl) and CI installer (test.yml) this
# repository uses. Through git, because raw.githubusercontent.com refuses some
# GitHub runners (503).
const DOCSFITS = mktempdir()
run(`git clone -q --no-checkout https://github.com/nsiccha/DocsFits.jl $DOCSFITS`)
run(`git -C $DOCSFITS checkout -q --detach 764cc2b6f0de4674fa518ec750e400be3248d474`)
