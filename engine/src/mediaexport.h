/* Copyright (C) 2024-2026 OpenXTalk Contributors.

This file is part of LiveCode / OpenXTalk.

LiveCode is free software; you can redistribute it and/or modify it under
the terms of the GNU General Public License v3 as published by the Free
Software Foundation. */

#ifndef __MEDIA_EXPORT_H__
#define __MEDIA_EXPORT_H__

class MCInternalMediaExport : public MCStatement
{
public:
	MCInternalMediaExport(void);
	virtual ~MCInternalMediaExport(void);

	virtual Parse_stat parse(MCScriptPoint& sp);
	virtual void exec_ctxt(MCExecContext& ctxt);

private:
	MCChunk *m_object;
	MCExpression *m_dest;
};

#endif
