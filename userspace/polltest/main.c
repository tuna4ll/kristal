#include <errno.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/select.h>
#include <time.h>
#include <unistd.h>

static long now(void)
{
	struct timespec time;
	clock_gettime(CLOCK_MONOTONIC, &time);
	return time.tv_sec * 1000 + time.tv_nsec / 1000000;
}

static void on_user(int signal)
{
}

int main(int argc, char **argv)
{
	if (argc > 1 && !strcmp(argv[1], "stdin")) {
		struct pollfd input = { 0, POLLIN, 0 };
		printf("waiting for input\n");
		fflush(stdout);
		int ready = poll(&input, 1, -1);
		char line[64];
		ssize_t count = read(0, line, sizeof line - 1);
		line[count > 0 ? count : 0] = 0;
		printf("stdin ready %d: %s", ready, line);
		return 0;
	}

	int fds[2];
	pipe(fds);
	struct pollfd entry = { fds[0], POLLIN, 0 };
	long start = now();
	int ready = poll(&entry, 1, 300);
	printf("empty pipe: %d after %s\n", ready, now() - start >= 250 ? "the timeout" : "too short");

	pid_t pid = fork();
	if (pid == 0) {
		usleep(400000);
		write(fds[1], "x", 1);
		_exit(0);
	}
	start = now();
	ready = poll(&entry, 1, -1);
	printf("woken by writer: %d %s %s\n", ready, entry.revents & POLLIN ? "POLLIN" : "-", now() - start >= 300 ? "late" : "early");

	char byte;
	read(fds[0], &byte, 1);
	close(fds[1]);
	ready = poll(&entry, 1, 1000);
	printf("writer closed: %d %s\n", ready, entry.revents & POLLHUP ? "POLLHUP" : "-");

	int other[2];
	pipe(other);
	fd_set reads, writes;
	FD_ZERO(&reads);
	FD_ZERO(&writes);
	FD_SET(other[0], &reads);
	FD_SET(other[1], &writes);
	struct timeval zero = { 0, 0 };
	ready = select(other[1] + 1, &reads, &writes, 0, &zero);
	printf("select: %d readable %d writable %d\n", ready, FD_ISSET(other[0], &reads) != 0, FD_ISSET(other[1], &writes) != 0);

	signal(SIGUSR1, on_user);
	pid_t parent = getpid();
	pid = fork();
	if (pid == 0) {
		usleep(300000);
		kill(parent, SIGUSR1);
		_exit(0);
	}
	struct pollfd idle = { other[0], POLLIN, 0 };
	ready = poll(&idle, 1, -1);
	printf("signal: %d %s\n", ready, ready < 0 && errno == EINTR ? "EINTR" : "-");
	return 0;
}
