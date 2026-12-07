.PHONY: all test

PERL=	perl

make-all: make all

make:
	cd codesets && ${PERL} Makefile.PL
	cd gengenlib && ${PERL} Makefile.PL
	cd genlib && ${PERL} Makefile.PL
	cd siteconf && ${PERL} Makefile.PL
	cd siteconf-doit && ${PERL} Makefile.PL
	cd siteconf-l10n && ${PERL} Makefile.PL LINGUAS="en zh"
	cd siteconf-ninja && ${PERL} Makefile.PL
	cd siteconf-redo && ${PERL} Makefile.PL
	cd siteconf-task && ${PERL} Makefile.PL
	cd template-provider && ${PERL} Makefile.PL
	cd textdomain && ${PERL} Makefile.PL

make-all:
	cd codesets && ${MAKE}
	cd gengenlib && ${MAKE}
	cd genlib && ${MAKE}
	cd siteconf && ${MAKE}
	cd siteconf-doit && ${MAKE}
	cd siteconf-l10n && ${MAKE}
	cd siteconf-ninja && ${MAKE}
	cd siteconf-redo && ${MAKE}
	cd siteconf-task && ${MAKE}
	cd template-provider && ${MAKE}
	cd textdomain && ${MAKE}

test:
	./env.pl prove */t
