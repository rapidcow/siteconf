.PHONY: all test

PERL=	perl
# The packages, each after the ones it needs.  Name fewer to build and
# test without the rest, as on a host without the doit command:
#   make MODULES='codesets textdomain gengenlib genlib siteconf'
# SKIP names packages to leave out of MODULES:
#   make SKIP='siteconf-doit siteconf-redo' test
MODULES=	codesets textdomain gengenlib genlib template-provider \
		siteconf-l10n siteconf \
		siteconf-doit siteconf-ninja siteconf-redo siteconf-task
SKIP=
LINGUAS=	en zh

make-all: make all

make:
	for m in ${MODULES}; do \
		case " ${SKIP} " in *" $$m "*) continue;; esac; \
		case $$m in \
		siteconf-l10n) set -- LINGUAS="${LINGUAS}";; \
		*) set --;; \
		esac; \
		(cd $$m && ${PERL} Makefile.PL "$$@") || exit 1; \
	done

make-all:
	for m in ${MODULES}; do \
		case " ${SKIP} " in *" $$m "*) continue;; esac; \
		(cd $$m && ${MAKE}) || exit 1; \
	done

test:
	set --; \
	for m in ${MODULES}; do \
		case " ${SKIP} " in *" $$m "*) continue;; esac; \
		set -- "$$@" $$m/t; \
	done; \
	${PERL} env.pl prove "$$@"
