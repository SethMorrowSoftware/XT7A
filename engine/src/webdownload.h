/* webdownload.h — in-engine chunked file downloader.

   Provides the webDownload command family. Downloads run on background
   worker threads against raw TCP sockets (POSIX / Winsock2) using a
   minimal hand-rolled HTTP/1.1 client — no external networking
   libraries are used.

   Chunked + resumable: partial data is kept in '<dest>.oxtpart' with
   resume state in '<dest>.oxtstate', so an interrupted download can
   continue via HTTP Range requests. If the target URL resolves to a
   folder containing '_index.oxtdir', the download fans out into one
   child job per listed file. */

#ifndef __WEB_DOWNLOAD__
#define __WEB_DOWNLOAD__

#include "statemnt.h"
#include "funcs.h"

///////////////////////////////////////////////////////////////////////////////
// Syntax object classes

// webDownload <url> , <localDir>          — assigns the job id to 'it'
class MCWebDownload : public MCStatement
{
	MCExpression *url;
	MCExpression *dir;
public:
	MCWebDownload()
	{
		url = dir = NULL;
	}
	virtual ~MCWebDownload();
	virtual Parse_stat parse(MCScriptPoint &);
	virtual void exec_ctxt(MCExecContext &);
};

enum WebDownloadCtlAction
{
	kWebDownloadCtlCancel,
	kWebDownloadCtlPause,
	kWebDownloadCtlResume,
};

// webDownloadCancel|webDownloadPause|webDownloadResume <id>
class MCWebDownloadControl : public MCStatement
{
	MCExpression *id;
	WebDownloadCtlAction action;
public:
	MCWebDownloadControl(WebDownloadCtlAction p_action)
	{
		id = NULL;
		action = p_action;
	}
	virtual ~MCWebDownloadControl();
	virtual Parse_stat parse(MCScriptPoint &);
	virtual void exec_ctxt(MCExecContext &);
};

// the webDownloadStatus(<id>) — returns an array: state,bytes,total,error,url,localPath
class MCWebDownloadStatus : public MCFunction
{
	MCExpression *id;
public:
	MCWebDownloadStatus()
	{
		id = NULL;
	}
	virtual ~MCWebDownloadStatus();
	virtual Parse_stat parse(MCScriptPoint &sp, Boolean the);
	virtual void eval_ctxt(MCExecContext &, MCExecValue &);
};

// the webDownloads — returns an array keyed by job id, values are state names
class MCWebDownloads : public MCFunction
{
public:
	virtual void eval_ctxt(MCExecContext &, MCExecValue &);
};

// the webDownloadChildren(<id>) — returns a comma-separated list of child job ids
class MCWebDownloadChildren : public MCFunction
{
	MCExpression *id;
public:
	MCWebDownloadChildren()
	{
		id = NULL;
	}
	virtual ~MCWebDownloadChildren();
	virtual Parse_stat parse(MCScriptPoint &sp, Boolean the);
	virtual void eval_ctxt(MCExecContext &, MCExecValue &);
};

#endif // __WEB_DOWNLOAD__
