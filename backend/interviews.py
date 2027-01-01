from typing import Literal

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field

Level = Literal["beginner", "intermediate", "advanced"]


class Edit(BaseModel):
    level: Level
    duration: int = Field(ge=5, le=60)
    status: Literal["in_progress", "completed"] = "in_progress"


class New(Edit):
    role_id: int
    type: Literal["technical", "behavioral"]


def make_router(current_user):
    router = APIRouter(prefix="/api")

    @router.get("/roles")
    def roles(user=Depends(current_user)):
        return user["db"].table("job_roles").select("*").order("id").execute().data

    @router.get("/dashboard")
    def dashboard(user=Depends(current_user)):
        return user["db"].table("dashboard_stats").select("*").execute().data[0]

    @router.get("/interviews")
    def view(q: str = "", role_id: int = 0, level: str = "", status: str = "", user=Depends(current_user)):
        query = (user["db"].table("interviews").select("*, job_roles!inner(name)")
                 .eq("user_id", user["profile"]["id"]))
        if q.strip():
            query = query.ilike("job_roles.name", f"%{q.strip()}%")
        if role_id:
            query = query.eq("role_id", role_id)
        if level:
            query = query.eq("level", level)
        if status:
            query = query.eq("status", status)
        return query.order("started_at", desc=True).execute().data

    @router.post("/interviews")
    def add(body: New, user=Depends(current_user)):
        db = user["db"]
        questions = (db.table("questions").select("id,text").eq("role_id", body.role_id)
                     .eq("type", body.type).limit(5).execute().data)
        if not questions:
            raise HTTPException(400, "No questions for this role and type yet. HR uses behavioral.")
        row = db.table("interviews").insert(
            {**body.model_dump(), "user_id": user["profile"]["id"]}).execute().data[0]
        db.table("interview_questions").insert([
            {"interview_id": row["id"], "question_id": x["id"], "order_no": n, "text": x["text"]}
            for n, x in enumerate(questions, 1)]).execute()
        return row

    def own(query, interview_id, user):
        data = query.eq("id", interview_id).eq("user_id", user["profile"]["id"]).execute().data
        if not data:
            raise HTTPException(404, "Interview not found.")
        return data[0]

    @router.put("/interviews/{interview_id}")
    def edit(interview_id: int, body: Edit, user=Depends(current_user)):
        return own(user["db"].table("interviews").update(body.model_dump()), interview_id, user)

    @router.delete("/interviews/{interview_id}")
    def delete(interview_id: int, user=Depends(current_user)):
        own(user["db"].table("interviews").delete(), interview_id, user)
        return {"message": "Deleted."}

    return router
