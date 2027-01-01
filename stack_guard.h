#ifndef J2_STACK_GUARD_H
#define J2_STACK_GUARD_H
#include <pthread.h>
#if defined(__linux__)
extern int pthread_getattr_np(pthread_t thread, pthread_attr_t *attr);
#endif
#endif
