.PHONY: make-all make all test xtest install

PERL=	perl
PROVE=	prove
# The packages, each after the ones it needs.  Name fewer to build and
# test without the rest, as on a host without the doit command:
#   make MODS='codesets textdomain gengenlib genlib siteconf'
# SKIP names packages to leave out of MODS:
#   make SKIP='siteconf-doit siteconf-redo' test
MODS=	codesets textdomain gengenlib genlib template-provider \
	siteconf-l10n siteconf \
	siteconf-doit siteconf-ninja siteconf-redo siteconf-task
SKIP=
LINGUAS=	en zh

make-all:
	for m in ${MODS}; do \
		case " ${SKIP} " in *" $$m "*) continue;; esac; \
		case $$m in \
		siteconf-l10n) set -- LINGUAS="${LINGUAS}";; \
		*) set --;; \
		esac; \
		(cd $$m && ${PERL} ../env.pl ${PERL} Makefile.PL "$$@" && ${MAKE}) || exit; \
	done

make:
	for m in ${MODS}; do \
		case " ${SKIP} " in *" $$m "*) continue;; esac; \
		case $$m in \
		siteconf-l10n) set -- LINGUAS="${LINGUAS}";; \
		*) set --;; \
		esac; \
		(cd $$m && ${PERL} ../env.pl ${PERL} Makefile.PL "$$@") || exit; \
	done

all:
	for m in ${MODS}; do \
		case " ${SKIP} " in *" $$m "*) continue;; esac; \
		(cd $$m && ${MAKE}) || exit; \
	done

test:
	set --; \
	for m in ${MODS}; do \
		case " ${SKIP} " in *" $$m "*) continue;; esac; \
		set -- "$$@" $$m/t; \
	done; \
	${PERL} env.pl ${PROVE} "$$@"

xtest:
	for m in ${MODS}; do \
		case " ${SKIP} " in *" $$m "*) continue;; esac; \
		(cd $$m && ${MAKE} xtest) || exit; \
	done

install:
	for m in ${MODS}; do \
		case " ${SKIP} " in *" $$m "*) continue;; esac; \
		(cd $$m && ${MAKE} install) || exit; \
	done
