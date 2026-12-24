#ifndef CACAITESTHOME_H
#define CACAITESTHOME_H

/// The temporary directory `ACAI_HOME` points at for the life of this test process. It is created and
/// exported when the image loads, before any test runs, and removed when the process exits.
const char *acai_test_home(void);

#endif
