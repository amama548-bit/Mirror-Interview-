import os, re
from pathlib import Path

import httpx
from dotenv import load_dotenv
from fastapi import Depends, FastAPI, Header, HTTPException
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel
from supabase import create_client

ROOT = Path(__file__).resolve().parent.parent
load_dotenv(ROOT / ".env")
URL = os.environ["SUPABASE_URL"]
KEY = os.environ["SUPABASE_ANON_KEY"]

app = FastAPI()


def client():
    # Har request ka apna client, taake users ke sessions mix na hon
    return create_client(URL, KEY)


class Login(BaseModel):
    email: str
    password: str


class Register(Login):
    name: str


class Profile(BaseModel):
    name: str


class Refresh(BaseModel):
    refresh_token: str


@app.exception_handler(RequestValidationError)
def bad_input(request, exc):
    return JSONResponse({"detail": "Please fill all fields correctly."}, status_code=400)


def check(email, password):
    if not re.fullmatch(r"[^@\s]+@[^@\s]+\.[^@\s]+", email.strip()):
        raise HTTPException(400, "Enter a valid email address.")
    if len(password) < 6:
        raise HTTPException(400, "Password must be at least 6 characters.")


def check_name(name):
    if len(name.strip()) < 2:
        raise HTTPException(400, "Name must be at least 2 characters.")
    return name.strip()


def tokens(session):
    return {"access_token": session.access_token, "refresh_token": session.refresh_token}


def current_user(authorization: str = Header("")):
    token = authorization.removeprefix("Bearer ").strip()
    if not token:
        raise HTTPException(401, "Please log in.")
    db = client()
    try:
        user = db.auth.get_user(token).user
    except Exception:
        raise HTTPException(401, "Session expired. Please log in again.")
    db.postgrest.auth(token)  # RLS isi user ke hisaab se lagegi
    rows = db.table("profiles").select("*").eq("id", user.id).execute().data
    if not rows:
        raise HTTPException(403, "Profile not found.")
    return {"db": db, "token": token, "profile": rows[0]}


@app.post("/api/register")
def register(body: Register):
    check(body.email, body.password)
    name = check_name(body.name)
    try:
        res = client().auth.sign_up({"email": body.email.strip(), "password": body.password,
                                     "options": {"data": {"name": name}}})
    except Exception as e:
        raise HTTPException(400, str(e))
    if not res.session:
        raise HTTPException(400, "Account created. Confirm your email, then log in.")
    return tokens(res.session)


@app.post("/api/login")
def login(body: Login):
    check(body.email, body.password)
    try:
        res = client().auth.sign_in_with_password({"email": body.email.strip(), "password": body.password})
    except Exception:
        raise HTTPException(401, "Wrong email or password.")
    return tokens(res.session)


@app.post("/api/refresh")
def refresh(body: Refresh):
    try:
        res = client().auth.refresh_session(body.refresh_token)
        return tokens(res.session)
    except Exception:
        raise HTTPException(401, "Please log in again.")


@app.post("/api/logout")
def logout(user=Depends(current_user)):
    httpx.post(f"{URL}/auth/v1/logout?scope=local",
               headers={"apikey": KEY, "Authorization": f"Bearer {user['token']}"}, timeout=10)
    return {"message": "Logged out."}


@app.get("/api/me")
def me(user=Depends(current_user)):
    return user["profile"]


@app.put("/api/me")
def update_me(body: Profile, user=Depends(current_user)):
    name = check_name(body.name)
    res = user["db"].table("profiles").update({"name": name}).eq("id", user["profile"]["id"]).execute()
    return res.data[0]


@app.get("/api/admin/users")
def all_users(user=Depends(current_user)):
    if user["profile"]["role"] != "admin":
        raise HTTPException(403, "Admins only.")
    return user["db"].table("profiles").select("name,email,role").order("name").execute().data


from interviews import make_router
app.include_router(make_router(current_user))

app.mount("/", StaticFiles(directory=ROOT / "frontend", html=True), name="frontend")
