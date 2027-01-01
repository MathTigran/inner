FROM python:3.12-slim
WORKDIR /service
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt && useradd --system --uid 10001 feedback && mkdir /data && chown feedback /data
COPY feedback.py community.py comment_safety.py review.py ./
USER feedback
CMD ["uvicorn", "feedback:app", "--host", "0.0.0.0", "--port", "8000", "--no-access-log"]
